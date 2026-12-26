import { useEffect, useRef, useState } from 'react'
import { transcribe, type Access } from './ai'
import { clock, interrupt, JUDGES, verdict, type JudgeId, type Turn, type Verdict } from './coach'
import { LiveLine } from './line'
import { Busy, Problem, ReportView } from './parts'
import { save } from './store'
import { useRecorder } from './use'
import type { Live, Report, Word } from './voice'

const LIMIT = 180, MAX_CUTS = 4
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

export function Judge({ access, needKey, deck, clearDeck }: { access: Access | null; needKey: () => void; deck: string; clearDeck: () => void }) {
  const [judge, setJudge] = useState<JudgeId>('investor'), [about, setAbout] = useState(''), [turns, setTurns] = useState<Turn[]>([]), [mood, setMood] = useState<'listening' | 'thinking' | 'talking'>('listening')
  const [problem, setProblem] = useState(''), [end, setEnd] = useState<{ report: Report; words: Word[]; sound: Float32Array; verdict?: Verdict } | null>(null)
  const it = useRef({ turns: [] as Turn[], words: [] as Word[], from: 0, cuts: 0, lastCut: 0, busy: false, over: true, misses: 0, stop: new AbortController() })
  const context = [about.trim(), deck].filter(Boolean).join('\n')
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
      const { line } = await interrupt(access, { judge, context, turns: s.turns, left: MAX_CUTS - s.cuts, cue: SAYS[l.cue] ?? '', ended: quiet, signal: s.stop.signal })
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
    if (await start()) it.current.over = false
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
      const v = await verdict(access, judge, context, s.turns)
      setEnd({ report, words: s.words, sound, verdict: v })
      save({ id: Date.now(), kind: 'judge', title: `${JUDGES[judge].name}: ${about.trim() || 'pitch'}`, report, words: s.words, verdict: v })
    } catch (e) { setProblem((e as Error).message) }
  }
  useEffect(() => { if (state === 'on' && live.time >= LIMIT) finish() }, [live.time])
  useEffect(() => () => { it.current.over = true; it.current.stop.abort(); window.speechSynthesis?.cancel() }, [])

  const script = <ol className="script">{turns.map((t, i) => <li key={i} className={t.who}><b>{t.who === 'you' ? 'You' : JUDGES[judge].name}</b><p>{t.text}</p></li>)}</ol>

  if (state === 'on') return <section className="stage">
    <p className="time" role="timer">{clock(live.time)}<small> of {clock(LIMIT)}</small></p>
    <LiveLine points={points} />
    <p className={'cue' + (mood === 'talking' ? ' on' : '')} aria-live="assertive">{mood === 'talking' ? turns.at(-1)?.text : live.time < 5 ? 'Start pitching. The judge will cut in when you leave an opening.' : mood === 'thinking' ? 'The judge is thinking. Keep going.' : 'The judge is listening.'}</p>
    <Problem>{problem}</Problem>
    <button className="main big" onClick={finish}>I’m done</button>
    {script}
  </section>

  if (end) return <>
    <div className="head top"><h1>{end.verdict?.decision ?? 'The judge is deciding'}</h1><button className="main" onClick={begin}>Face them again</button></div>
    <Problem>{problem}</Problem>
    {!end.verdict && !problem && <Busy>Weighing up what you said</Busy>}
    {end.verdict && <>
      <section className="two"><div><h2>What worked</h2><ul>{end.verdict.convinced.map(x => <li key={x}>{x}</li>)}</ul>{!end.verdict.convinced.length && <p>Nothing convinced them yet.</p>}</div>
        <div><h2>Still in doubt</h2><ul>{end.verdict.doubts.map(x => <li key={x}>{x}</li>)}</ul></div></section>
      {end.verdict.answers.length > 0 && <section><h2>Your answers under pressure</h2><ol className="answers">{end.verdict.answers.map((x, i) => <li key={i}><h3>{x.question}</h3><p><b className={x.score < 6 ? 'hot' : ''}>{x.score} out of 10.</b> {x.why}</p><p className="better">Stronger: {x.stronger}</p></li>)}</ol></section>}
      <section><h2>Be ready for this next</h2><p className="lead">{end.verdict.next}</p></section></>}
    <ReportView report={end.report} words={end.words} sound={end.sound} />
    {turns.length > 0 && <section><h2>The whole exchange</h2>{script}</section>}
  </>

  return <>
    <section className="hero"><h1>Face a judge who cuts you off.</h1>
      <p>Pitch for up to three minutes. When you get vague, dodge, or drift, the judge interrupts out loud and you have to answer on the spot.</p></section>
    <section className="start">
      <fieldset className="seg"><legend>Who is listening?</legend>{(Object.keys(JUDGES) as JudgeId[]).map(j => <label key={j}><input type="radio" name="judge" checked={judge === j} onChange={() => setJudge(j)} /><span>{JUDGES[j].name}</span></label>)}</fieldset>
      <label className="field">What should they know first? <span>Optional</span><input value={about} onChange={e => setAbout(e.target.value)} maxLength={300} placeholder="Final-year project, 3 minutes, looking for a pilot" /></label>
      {deck && <p className="soft">They have read your slides. <button className="text" onClick={clearDeck}>Take the slides away</button></p>}
      <button className="main big" disabled={state === 'starting'} onClick={begin}>{!access ? 'Add your key to start' : state === 'starting' ? 'Opening the microphone…' : 'Walk in'}</button>
      <p className="soft">Headphones help, so the microphone does not hear the judge.</p>
      <Problem>{error}</Problem>
    </section>
  </>
}
