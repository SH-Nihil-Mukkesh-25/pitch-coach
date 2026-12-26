import { useEffect, useRef, useState } from 'react'
import { transcribe, type Access } from './ai'
import { clock, interrupt, JUDGES, verdict, type JudgeId, type Turn, type Verdict } from './coach'
import { LiveLine } from './line'
import { KINDS, papers, questionsFor, type Prep } from './interviews'
import { OCCASIONS, type Plan } from './occasions'
import { Busy, Gauges, KindPicker, Problem, QuestionCard, ReportView } from './parts'
import { save } from './store'
import { useRecorder } from './use'
import type { Live, Report, Word } from './voice'

/** An interview is a conversation, so it runs longer and has more questions in it. */
const LENGTH = (j: JudgeId, minutes: number) => (j === 'interviewer' ? { limit: minutes * 60, cuts: Math.round(minutes * 1.5) } : { limit: 180, cuts: 4 })
/** A pause this long means a sentence is over and it is fair to cut in. Fast talkers who never
 *  pause that long get cut off at a shorter one: judges do not wait forever. */
const BREATH = 0.5, SHORT_BREATH = 0.3, PATIENCE = 5
const SAYS = ['', 'has gone quiet', 'is rushing', 'sounds flat', 'is hard to hear']

const speak = (text: string) => new Promise<void>(done => {
  if (!('speechSynthesis' in window)) { setTimeout(done, 1500); return }
  speechSynthesis.cancel()
  const u = new SpeechSynthesisUtterance(text), voices = speechSynthesis.getVoices().filter(v => v.lang.startsWith('en'))
  u.voice = voices.find(v => /natural|google|premium|enhanced/i.test(v.name)) ?? voices[0] ?? null
  u.rate = 1.05
  // Some browsers never fire `end`, so never wait much longer than the line takes to say.
  const cap = setTimeout(done, 2500 + text.length * 85)
  u.onend = u.onerror = () => { clearTimeout(cap); done() }
  speechSynthesis.speak(u)
})

export function Judge({ access, needKey, plan, setPlan, prep, deck, clearDeck }: { access: Access | null; needKey: () => void; plan: Plan; setPlan: (p: Plan) => void; prep: Prep; deck: string; clearDeck: () => void }) {
  const [judge, setJudge] = useState<JudgeId>(deck && plan.occasion === 'interview' ? 'professor' : OCCASIONS[plan.occasion].judge), [about, setAbout] = useState(''), [turns, setTurns] = useState<Turn[]>([]), [mood, setMood] = useState<'listening' | 'thinking' | 'talking'>('listening')
  const [problem, setProblem] = useState(''), [end, setEnd] = useState<{ report: Report; words: Word[]; sound: Float32Array; verdict?: Verdict } | null>(null)
  const [minutes, setMinutes] = useState(5), interview = judge === 'interviewer', { limit: LIMIT, cuts: MAX_CUTS } = LENGTH(judge, minutes), list = questionsFor(plan.kind, prep), first = plan.question.trim() || list[0]!.q, them = JUDGES[judge].name.toLowerCase()
  const it = useRef({ turns: [] as Turn[], words: [] as Word[], from: 0, cuts: 0, lastCut: 0, busy: false, over: true, misses: 0, stop: new AbortController() })
  const context = [judge === 'interviewer' ? papers(prep, 4000, 1500) : about.trim(), deck].filter(Boolean).join('\n')
  const { rec, points, live, state, error, start, stop } = useRecorder(l => listen(l))
  const add = (t: Turn) => { it.current.turns.push(t); setTurns([...it.current.turns]) }

  /** Send what was said since last time, and add it to the script. */
  const hear = async (a: Access, to: number) => {
    const s = it.current, from = s.from
    if (to - from < 1) return
    const words = await transcribe(a, rec.current!.sound(from, to), null, from)
    s.from = to
    s.words.push(...words)
    if (words.length) add({ who: 'you', text: words.map(w => w.word).join(' '), at: from })
  }
  const listen = async (l: Live) => {
    const s = it.current, r = rec.current
    if (s.over || s.busy || !r || !access) return
    const quiet = l.silence > 4.5 && s.words.length > 0, ripe = Math.min(l.time - s.from - (s.cuts ? 9 : 12), l.time - s.lastCut - 9)
    const breath = l.silence > (ripe > PATIENCE ? SHORT_BREATH : BREATH) && l.silence < 2.5
    if (ripe < 0 || !(breath || quiet) || s.cuts >= MAX_CUTS) return
    s.busy = true
    try {
      const to = r.seconds
      setMood('thinking')
      await hear(access, to)
      const { line } = await interrupt(access, { judge, kind: plan.kind, context, turns: s.turns, left: MAX_CUTS - s.cuts, cue: SAYS[l.cue] ?? '', ended: quiet, signal: s.stop.signal })
      s.misses = 0
      if (line && !s.over) {
        s.cuts++
        r.hold(true)
        setMood('talking')
        add({ who: 'judge', text: line, at: r.seconds })
        await speak(line)
        r.hold(false)
        s.lastCut = r.seconds
      }
    } catch (e) {
      r.hold(false)
      // One slow answer should not end a pitch. Two in a row means something is wrong.
      if (!s.over && ++s.misses > 1) setProblem((e as Error).message)
    }
    s.busy = false
    if (!s.over) setMood('listening')
  }
  const begin = async () => {
    if (!access) { needKey(); return }
    it.current = { turns: [], words: [], from: 0, cuts: 0, lastCut: 0, busy: false, over: true, misses: 0, stop: new AbortController() }
    setTurns([]); setEnd(null); setProblem(''); setMood('listening')
    speechSynthesis?.getVoices()
    if (!(await start())) return
    const s = it.current, r = rec.current
    s.over = false
    // An interviewer goes first.
    if (interview && r) {
      const line = first
      s.busy = true
      r.hold(true); setMood('talking'); add({ who: 'judge', text: line, at: 0 })
      await speak(line)
      r.hold(false); s.busy = false
      if (!s.over) setMood('listening')
    }
  }
  const finish = async () => {
    const s = it.current, r = rec.current
    if (s.over || !r || !access) return
    s.over = true
    s.stop.abort()
    window.speechSynthesis?.cancel()
    stop()
    const sound = r.sound()
    setEnd({ report: await r.report(), words: [], sound })
    try {
      // Let a transcription that is already under way finish, so nothing is heard twice.
      while (s.busy) await new Promise(d => setTimeout(d, 100))
      await hear(access, r.seconds)
      const report = await r.report(s.words)
      setEnd({ report, words: s.words, sound })
      if (s.words.length < 12) { setProblem('There was too little to judge. Talk for a bit longer next time.'); return }
      const v = await verdict(access, judge, plan.kind, context, s.turns)
      setEnd({ report, words: s.words, sound, verdict: v })
      save({ id: Date.now(), kind: 'judge', title: `${JUDGES[judge].name}: ${interview ? KINDS[plan.kind].name : about.trim() || 'practice'}`, report, words: s.words, verdict: v })
    } catch (e) { setProblem((e as Error).message) }
  }
  useEffect(() => { if (state === 'on' && live.time >= LIMIT) finish() }, [live.time])
  useEffect(() => () => { it.current.over = true; it.current.stop.abort(); window.speechSynthesis?.cancel() }, [])

  const script = <ol className="script">{turns.map((t, i) => <li key={i} className={t.who}><b>{t.who === 'you' ? 'You' : JUDGES[judge].name}</b><p>{t.text}</p></li>)}</ol>

  const asked = turns.findLast(t => t.who === 'judge')?.text
  if (state === 'on') return <>
    <section className="stage recording">
      {asked && <h1 className={'asked' + (mood === 'talking' ? ' hot' : '')} aria-live="assertive">{asked}</h1>}
      <p className="time" role="timer"><span className="sr">Recording </span><span className="elapsed">{clock(live.time)}</span><small> of {clock(LIMIT)}</small></p>
      <LiveLine points={points} />
      <p className="cue">{mood === 'talking' ? `Listen to the ${them}.` : mood === 'thinking' ? `The ${them} is thinking. Keep going.` : live.time < 5 ? (interview ? 'Your turn. Follow-ups will come.' : `Start whenever you like. The ${them} will cut in when you leave an opening.`) : `The ${them} is listening.`}</p>
      <Problem>{problem}</Problem>
      <Gauges live={live} />
      <button className="main big" onClick={finish}><span aria-hidden="true" />I’m done</button>
    </section>
    <section className="exchange"><h2>Conversation</h2>{script}</section>
  </>

  if (end) return <>
    <div className="head top"><h1>{end.verdict?.decision ?? `The ${them} is deciding`}</h1><button className="main" onClick={begin}>Face them again</button></div>
    <Problem>{problem}</Problem>
    {!end.verdict && !problem && <Busy>Weighing up what you said</Busy>}
    {end.verdict && <>
      <section className="two"><div><h2>What worked</h2><ul>{end.verdict.convinced.map(x => <li key={x}>{x}</li>)}</ul>{!end.verdict.convinced.length && <p>Nothing stood out yet.</p>}</div>
        <div><h2>Still in doubt</h2><ul>{end.verdict.doubts.map(x => <li key={x}>{x}</li>)}</ul></div></section>
      {end.verdict.answers.length > 0 && <section><h2>Your answers under pressure</h2><ol className="answers">{end.verdict.answers.map((x, i) => <li key={i}><h3>{x.question}</h3><p><b className={x.score < 6 ? 'hot' : ''}>{x.score} out of 10.</b> {x.why}</p><p className="better">Stronger: {x.stronger}</p></li>)}</ol></section>}
      <section><h2>Be ready for this next</h2><p className="lead">{end.verdict.next}</p></section></>}
    <ReportView report={end.report} words={end.words} sound={end.sound} />
    {turns.length > 0 && <section><h2>The whole exchange</h2>{script}</section>}
  </>

  return <div className="interview">
    <section className="hero"><h1>{interview ? 'Sit a practice interview.' : 'Take the hard questions early.'}</h1>
      <p>{interview ? 'You get a question out loud, you answer out loud, and the follow-ups come from what you just said.' : 'Talk for up to three minutes. When you get vague, dodge, or drift, they interrupt out loud and you answer on the spot.'}</p></section>
    <section className="start">
      <fieldset className="seg"><legend>Who is asking?</legend>{(Object.keys(JUDGES) as JudgeId[]).map(j => <label key={j}><input type="radio" name="judge" checked={judge === j} onChange={() => setJudge(j)} /><span>{JUDGES[j].name}</span></label>)}</fieldset>
      {interview ? <>
        <KindPicker value={plan.kind} onPick={kind => setPlan({ ...plan, kind, question: questionsFor(kind, prep)[0]!.q })} />
        <QuestionCard list={list} value={plan.question} onChange={question => setPlan({ ...plan, question })} />
        <fieldset className="seg"><legend>How long?</legend>{[5, 10, 15].map(m => <label key={m}><input type="radio" name="minutes" checked={minutes === m} onChange={() => setMinutes(m)} /><span>{m} min</span></label>)}</fieldset>
        <p className="soft">{prep.resume || prep.job.trim() ? `They have read ${[prep.resume && 'your resume', prep.job.trim() && 'the job post'].filter(Boolean).join(' and ')}.` : 'They have not seen your resume yet.'} <a href="#prep">{prep.resume ? 'Change' : 'Add it'}</a></p></> : 
      <label className="field">What should they know first? <span>Optional</span><input value={about} onChange={e => setAbout(e.target.value)} maxLength={300} placeholder={judge === 'professor' ? 'Final-year project review' : 'Hackathon demo, 3 minutes'} /></label>}
      {deck && <p className="soft">They have read your slides. <button className="text" onClick={clearDeck}>Take the slides away</button></p>}
      <button className="main big go" disabled={state === 'starting'} onClick={begin}>{!access ? 'Add your key to start' : state === 'starting' ? 'Opening the microphone…' : interview ? 'Start the interview' : 'Walk in'}</button>
      <p className="soft">Headphones help, so the microphone does not hear the {them}.</p>
      <Problem>{error}</Problem>
    </section>
  </div>
}
