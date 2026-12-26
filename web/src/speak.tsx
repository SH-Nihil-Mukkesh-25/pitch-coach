import { useEffect, useRef, useState } from 'react'
import { transcribe, type Access } from './ai'
import { clock, coach, type Coaching } from './coach'
import sample from './sample.json'
import { LiveLine, VoiceLine } from './line'
import { Built } from './built'
import { nextQuestion, papers, questionsFor, type Prep } from './interviews'
import { OCCASIONS, type Occasion, type Plan } from './occasions'
import { Busy, Gauges, KindPicker, Problem, QuestionCard, ReportView } from './parts'
import { save, sessions } from './store'
import { CUES, useRecorder } from './use'
import type { Report, Span, Word } from './voice'

/** Where the engine heard a voice: everything between the pauses. */
export const spokenSpans = (r: Report): Span[] => {
  const first = r.line.findIndex(p => p[1] !== null) / 20, last = r.line.findLastIndex(p => p[1] !== null) / 20
  if (first < 0) return []
  const cuts = [first, ...r.pauses.flat(), last + 0.1], out: Span[] = []
  for (let i = 0; i + 1 < cuts.length; i += 2) out.push([cuts[i]!, cuts[i + 1]!])
  return out
}

type Take = { id: number; report: Report; words: Word[]; sound: Float32Array; coaching?: Coaching; last: Report | null }

export function Speak({ access, needKey, plan, setPlan, prep }: { access: Access | null; needKey: () => void; plan: Plan; setPlan: (p: Plan) => void; prep: Prep }) {
  const { rec, points, live, state, error, start, stop } = useRecorder()
  const o = OCCASIONS[plan.occasion], interview = plan.occasion === 'interview', list = questionsFor(plan.kind, prep)
  const [topic, setTopic] = useState(''), [limit, setLimit] = useState(o.time), about = (interview ? plan.question : topic).trim(), [take, setTake] = useState<Take | null>(null), [busy, setBusy] = useState(''), [problem, setProblem] = useState('')
  const now = useRef(0)

  const finish = async () => {
    const r = rec.current
    if (!r) return
    stop()
    const id = Date.now(), report = await r.report(), sound = r.sound(), last = (await sessions()).find(s => s.kind === 'speak' && s.report.score !== null)?.report ?? null
    const t: Take = { id, report, words: [], sound, last }
    setTake(t)
    if (report.speaking < 1) { setProblem('No voice was heard. Check that the right microphone is on, then try again.'); return }
    save({ id, kind: 'speak', title: about || 'Practice', report, words: [] })
    if (access) deepen(t, access)
  }
  const deepen = async (t: Take, a: Access) => {
    const mine = ++now.current, on = () => mine === now.current
    setProblem('')
    try {
      setBusy('Writing down what you said')
      const words = await transcribe(a, t.sound, spokenSpans(t.report)), report = await rec.current!.report(words)
      if (!on()) return
      let full: Take = { ...t, words, report }
      setTake(full)
      if (words.length >= 15) {
        setBusy('Finding what to work on')
        full = { ...full, coaching: await coach(a, report, words, about, t.last, plan.occasion, plan.kind, papers(prep, 4000, 1500)) }
        if (!on()) return
        setTake(full)
      }
      save({ id: t.id, kind: 'speak', title: about || words.slice(0, 7).map(w => w.word).join(' ') || 'Practice', report: full.report, words, coaching: full.coaching })
    } catch (e) { if (on()) setProblem((e as Error).message) }
    if (on()) setBusy('')
  }
  // Someone adds a key after recording: go straight on with the take they already have.
  useEffect(() => { if (access && take && !take.words.length && take.report.speaking >= 1 && !busy) deepen(take, access) }, [access])
  useEffect(() => { if (state === 'on' && live.time >= limit) finish() }, [live.time])
  const choose = (occasion: Occasion) => { setPlan({ ...plan, occasion }); setLimit(OCCASIONS[occasion].time) }
  const again = async () => { now.current++; setBusy(''); setProblem(''); setTake(null); await start() }

  if (state === 'on') return <section className="stage recording">
    <h1 className="asked">{about || o.untitled}</h1>
    <p className="time" role="timer"><span className="sr">Recording </span><span className="elapsed">{clock(live.time)}</span><small> of {clock(limit)}</small></p>
    <LiveLine points={points} />
    <p className={'cue' + (live.cue ? ' on' : '')} aria-live="polite">{CUES[live.cue] || (live.time < 4 ? 'Listening. Start whenever you like.' : '')}</p>
    <Gauges live={live} />
    <button className="main big" onClick={finish}><span aria-hidden="true" />I’m done</button>
  </section>

  if (take) return <>
    <div className="head top"><h1>{about || o.untitled}</h1><div className="row"><button className="main" onClick={again}>Go again</button>{interview && <button onClick={() => { now.current++; setBusy(''); setProblem(''); setTake(null); setPlan({ ...plan, question: nextQuestion(list, plan.question) }) }}>Next question</button>}</div></div>
    <Problem>{problem}</Problem>
    {take.report.speaking >= 1 && <>
      {busy && <Busy>{busy}</Busy>}
      {!busy && problem && access && <p><button onClick={() => deepen(take, access)}>Try that part again</button></p>}
      <ReportView {...take} />
      {!access && <section className="ask"><h2>Want notes on what you said, too?</h2><p>Everything above was measured on this device, with no AI. Add your own key to get your words written out, fillers marked, and three things to fix.</p><button className="main" onClick={needKey}>Add your key</button></section>}
    </>}
  </>

  return <>
    <section className="home">
      <h1>Practise for interviews, presentations and pitches. See how you sound.</h1>
      <div className="setup">
        <fieldset className="for"><legend>What are you getting ready for?</legend>{(Object.keys(OCCASIONS) as Occasion[]).map(k => <label key={k}><input type="radio" name="for" checked={plan.occasion === k} onChange={() => choose(k)} /><span><b>{OCCASIONS[k].name}</b><small>{OCCASIONS[k].line}</small></span></label>)}</fieldset>
        {interview && <KindPicker value={plan.kind} onPick={kind => setPlan({ ...plan, kind, question: questionsFor(kind, prep)[0]!.q })} />}
        {interview && !prep.resume && <a href="#prep">Add your resume</a>}
      </div>
      <div className="prompt">
        {interview ? <QuestionCard list={list} value={plan.question} onChange={question => setPlan({ ...plan, question })} />
          : <><h2>{o.untitled}</h2><label className="field">{o.ask} <span>Optional</span><input value={topic} onChange={e => setTopic(e.target.value)} maxLength={120} placeholder={o.example} /></label></>}
      </div>
      <figure>
        <figcaption><strong>Sample voice</strong> John F. Kennedy, 1961</figcaption>
        <div role="img" aria-label="Kennedy pauses between phrases, then finishes with a sharp rise and fall in pitch."><VoiceLine fit report={sample as unknown as Report} /></div>
        <p>Height shows pitch. Thickness shows volume. Gaps are pauses.</p>
      </figure>
      <div className="start">
        <fieldset className="seg"><legend>Time limit</legend>{o.times.map(s => <label key={s}><input type="radio" name="limit" checked={limit === s} onChange={() => setLimit(s)} /><span>{s / 60} min</span></label>)}</fieldset>
        <button className="main big go" disabled={state === 'starting'} onClick={start}>
          <svg aria-hidden="true" width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v4M9 22h6"/></svg>
          {state === 'starting' ? 'Opening the microphone…' : interview ? 'Start answering' : 'Start talking'}</button>
        <p className="soft">No key or login needed to start.{plan.occasion === 'presentation' && <> Have slides? <a href="#slides">Rehearse with them</a></>}</p>
        <Problem>{error}</Problem>
      </div>
    </section>
    <Built />
  </>
}
