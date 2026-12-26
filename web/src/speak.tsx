import { useEffect, useRef, useState } from 'react'
import { transcribe, type Access } from './ai'
import { clock, coach, type Coaching } from './coach'
import sample from './sample.json'
import { LiveLine, VoiceLine } from './line'
import { Busy, Gauges, Problem, ReportView } from './parts'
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

export function Speak({ access, needKey }: { access: Access | null; needKey: () => void }) {
  const { rec, points, live, state, error, start, stop } = useRecorder()
  const [about, setAbout] = useState(''), [limit, setLimit] = useState(120), [take, setTake] = useState<Take | null>(null), [busy, setBusy] = useState(''), [problem, setProblem] = useState('')
  const now = useRef(0)

  const finish = async () => {
    const r = rec.current
    if (!r) return
    stop()
    const id = Date.now(), report = await r.report(), sound = r.sound(), last = (await sessions()).find(s => s.kind === 'speak' && s.report.score !== null)?.report ?? null
    const t: Take = { id, report, words: [], sound, last }
    setTake(t)
    if (report.speaking < 1) { setProblem('No voice was heard. Check that the right microphone is on, then try again.'); return }
    save({ id, kind: 'speak', title: about.trim() || 'Practice', report, words: [] })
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
        full = { ...full, coaching: await coach(a, report, words, about, t.last) }
        if (!on()) return
        setTake(full)
      }
      save({ id: t.id, kind: 'speak', title: about.trim() || words.slice(0, 7).map(w => w.word).join(' ') || 'Practice', report: full.report, words, coaching: full.coaching })
    } catch (e) { if (on()) setProblem((e as Error).message) }
    if (on()) setBusy('')
  }
  // Someone adds a key after recording: go straight on with the take they already have.
  useEffect(() => { if (access && take && !take.words.length && take.report.speaking >= 1 && !busy) deepen(take, access) }, [access])
  useEffect(() => { if (state === 'on' && live.time >= limit) finish() }, [live.time])
  const again = async () => { now.current++; setBusy(''); setProblem(''); setTake(null); await start() }

  if (state === 'on') return <section className="stage">
    <p className="time" role="timer">{clock(live.time)}<small> of {clock(limit)}</small></p>
    <LiveLine points={points} />
    <p className={'cue' + (live.cue ? ' on' : '')} aria-live="polite">{CUES[live.cue] || (live.time < 4 ? 'Listening. Start whenever you like.' : '\u00a0')}</p>
    <Gauges live={live} />
    <button className="main big" onClick={finish}>I’m done</button>
  </section>

  if (take) return <>
    <div className="head top"><h1>{about.trim() || 'Your pitch'}</h1><button className="main" onClick={again}>Go again</button></div>
    <Problem>{problem}</Problem>
    {take.report.speaking >= 1 && <>
      {busy && <Busy>{busy}</Busy>}
      {!busy && problem && access && <p><button onClick={() => deepen(take, access)}>Try that part again</button></p>}
      <ReportView {...take} />
      {!access && <section className="ask"><h2>Want notes on what you said, too?</h2><p>Everything above was measured on this device, with no AI. Add your own key to get your words written out, fillers marked, and three things to fix.</p><button className="main" onClick={needKey}>Add your key</button></section>}
    </>}
  </>

  return <>
    <section className="hero"><h1>Say it out loud. See what they hear.</h1>
      <p>Pitch Coach listens while you talk and draws your voice as one line. You see where you rushed, went flat, or let a sentence die.</p></section>
    <section className="start">
      <label className="field">What are you pitching? <span>Optional</span><input value={about} onChange={e => setAbout(e.target.value)} maxLength={120} placeholder="An app that helps small shops get paid on time" /></label>
      <fieldset className="seg"><legend>Time limit</legend>{[60, 120, 180, 300].map(s => <label key={s}><input type="radio" name="limit" checked={limit === s} onChange={() => setLimit(s)} /><span>{s / 60} min</span></label>)}</fieldset>
      <button className="main big" disabled={state === 'starting'} onClick={start}>{state === 'starting' ? 'Opening the microphone…' : 'Start talking'}</button>
      <p className="soft">No key or login needed to start.</p>
      <Problem>{error}</Problem>
    </section>
    <figure><VoiceLine fit report={sample as unknown as Report} /><figcaption>John F. Kennedy, 1961, measured by the same engine. Notice the long gaps. He let every line land.</figcaption></figure>
  </>
}
