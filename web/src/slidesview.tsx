import { useEffect, useRef, useState } from 'react'
import { PROVIDERS, transcribe, type Access } from './ai'
import { clock, JUDGES, reviewSlides, shareOut, type JudgeId, type Slide, type SlideNote } from './coach'
import { LiveLine } from './line'
import type { Plan } from './occasions'
import { Busy, Problem, ReportView } from './parts'
import { MAX_SLIDES, openDeck } from './slides'
import { spokenSpans } from './speak'
import { save } from './store'
import { CUES, useRecorder } from './use'
import type { Report, Word } from './voice'

export function Slides({ access, needKey, plan, face }: { access: Access | null; needKey: () => void; plan: Plan; face: (deck: string) => void }) {
  const { rec, points, live, state, error, start, stop } = useRecorder()
  const [name, setName] = useState(''), [slides, setSlides] = useState<Slide[]>([]), [notes, setNotes] = useState<SlideNote[]>([]), [judge, setJudge] = useState<JudgeId>(plan.occasion === 'pitch' ? 'investor' : 'professor'), [total, setTotal] = useState(plan.occasion === 'pitch' ? 180 : 300)
  const [busy, setBusy] = useState(''), [problem, setProblem] = useState(''), [at, setAt] = useState(0), [over, setOver] = useState(false)
  const [done, setDone] = useState<{ report: Report; words: Word[]; sound: Float32Array; spent: number[] } | null>(null)
  const changes = useRef<number[]>([]), pick = useRef<HTMLInputElement>(null)

  const load = async (f?: File) => {
    if (!f) return
    setProblem(''); setNotes([]); setDone(null); setBusy('Opening your slides')
    try { setSlides(await openDeck(f)); setName(f.name.replace(/\.pdf$/i, '')) } catch (e) { setProblem((e as Error).message) }
    setBusy('')
  }
  const review = async () => {
    if (!access) { needKey(); return }
    setProblem(''); setBusy(`Reading slide 1 of ${slides.length}`)
    try { setNotes(await reviewSlides(access, slides, total, judge, PROVIDERS[access.provider].images, n => setBusy(n < slides.length ? `Reading slide ${n + 1} of ${slides.length}` : 'Sharing out the time'))) }
    catch (e) { setProblem((e as Error).message) }
    setBusy('')
  }
  const rehearse = async () => { changes.current = [0]; setAt(0); setDone(null); setProblem(''); await start() }
  const go = (to: number) => { if (to < 0 || to >= slides.length) return; changes.current[to] ??= live.time; if (to > at) changes.current[to] = rec.current?.seconds ?? live.time; setAt(to) }
  const finish = async () => {
    const r = rec.current!
    stop()
    const sound = r.sound(), secs = r.seconds, spent = slides.map((_, i) => (changes.current[i] === undefined ? 0 : (changes.current.slice(i + 1).find(x => x !== undefined) ?? secs) - changes.current[i]!))
    let report = await r.report(), words: Word[] = []
    setDone({ report, words, sound, spent })
    if (access && report.speaking > 1) {
      setBusy('Writing down what you said')
      try { words = await transcribe(access, sound, spokenSpans(report)); report = await r.report(words); setDone({ report, words, sound, spent }) } catch (e) { setProblem((e as Error).message) }
      setBusy('')
    }
    save({ id: Date.now(), kind: 'slides', title: name, report, words, perSlide: spent.map((x, i) => ({ spent: x, planned: notes[i]?.seconds ?? 0 })) })
  }
  useEffect(() => {
    if (state !== 'on') return
    const k = (e: KeyboardEvent) => { if (['ArrowRight', 'PageDown', ' '].includes(e.key)) { e.preventDefault(); go(at + 1) } if (['ArrowLeft', 'PageUp'].includes(e.key)) go(at - 1) }
    addEventListener('keydown', k)
    return () => removeEventListener('keydown', k)
  }, [state, at])

  if (state === 'on') {
    const left = notes[at] ? notes[at].seconds - (live.time - (changes.current[at] ?? 0)) : null
    return <section className="stage wide">
      <div className="head"><p className="time" role="timer">{clock(live.time)}<small> of {clock(total)}</small></p>{left !== null && <p className={left < 0 ? 'cue on' : 'soft'}>{left < 0 ? `${Math.round(-left)} seconds over on this slide` : `${Math.round(left)} seconds left on this slide`}</p>}</div>
      <img className="slide" src={slides[at]!.image} alt={`Slide ${at + 1}`} />
      <div className="row"><button onClick={() => go(at - 1)} disabled={!at}>Back</button><span>{at + 1} of {slides.length}</span><button className="main" onClick={() => (at + 1 < slides.length ? go(at + 1) : finish())}>{at + 1 < slides.length ? 'Next slide' : 'I’m done'}</button>{at + 1 < slides.length && <button className="text" onClick={finish}>Stop here</button>}</div>
      <LiveLine points={points} /><p className={'cue' + (live.cue ? ' on' : '')} aria-live="polite">{CUES[live.cue] || '\u00a0'}</p>
    </section>
  }
  if (done) return <>
    <div className="head top"><h1>{name}</h1><button className="main" onClick={rehearse}>Go again</button></div>
    <Problem>{problem}</Problem>{busy && <Busy>{busy}</Busy>}
    <section><h2>Time on each slide</h2><ol className="times">{done.spent.map((s, i) => { const plan = notes[i]?.seconds ?? 0, top = Math.max(...done.spent, ...notes.map(n => n.seconds), 1); return <li key={i} className={plan && s > plan * 1.35 ? 'hot' : ''}><span>{i + 1}</span><div><i style={{ width: `${(s / top) * 100}%` }} />{plan > 0 && <u style={{ left: `${(plan / top) * 100}%` }} />}</div><b>{Math.round(s)}s</b></li> })}</ol>{notes.length > 0 && <p className="soft">The small line is the time each slide was given. Yellow ran well over.</p>}</section>
    <ReportView report={done.report} words={done.words} sound={done.sound} />
    <p><button onClick={() => setDone(null)}>Back to the slides</button></p>
  </>

  return <>
    <section className="hero"><h1>{slides.length ? name : 'Bring your slides.'}</h1>{!slides.length && <p>For class presentations, project reviews and pitch decks. Drop in a PDF and get one clear fix per slide, words to say, and a time for each. Then rehearse against the clock.</p>}</section>
    <Problem>{problem || error}</Problem>
    {!slides.length && <button className={'drop' + (over ? ' over' : '')} disabled={!!busy} onClick={() => pick.current!.click()} onDragOver={e => { e.preventDefault(); setOver(true) }} onDragLeave={() => setOver(false)} onDrop={e => { e.preventDefault(); setOver(false); load(e.dataTransfer.files[0]) }}>
      <svg width="40" height="40" viewBox="0 0 32 32" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M3 24v3h26v-3M16 21V4m-7 7 7-7 7 7"/></svg>
      <b>{busy || 'Choose a PDF'}</b><span>Up to {MAX_SLIDES} slides. It opens on your device.</span></button>}
    <input ref={pick} type="file" accept="application/pdf" hidden onChange={e => { load(e.target.files?.[0]); e.target.value = '' }} />
    {slides.length > 0 && <>
      <section className="start">
        <fieldset className="seg"><legend>Who is it for?</legend>{(Object.keys(JUDGES) as JudgeId[]).map(j => <label key={j}><input type="radio" name="sj" checked={judge === j} onChange={() => setJudge(j)} /><span>{JUDGES[j].name}</span></label>)}</fieldset>
        <fieldset className="seg"><legend>How long do you have?</legend>{[120, 180, 300, 600].map(s => <label key={s}><input type="radio" name="st" checked={total === s} onChange={() => { setTotal(s); setNotes(n => shareOut(n, s)) }} /><span>{s / 60} min</span></label>)}</fieldset>
        {busy ? <Busy>{busy}</Busy> : <div className="row"><button className={notes.length ? '' : 'main'} onClick={review}>{!access ? 'Add your key for a review' : notes.length ? 'Review again' : 'Review my slides'}</button><button className={notes.length ? 'main' : ''} disabled={state === 'starting'} onClick={rehearse}>Rehearse</button>
          {notes.length > 0 && <button onClick={() => face(slides.map((s, i) => `Slide ${i + 1}: ${notes[i]?.point}. ${s.text.slice(0, 300)}`).join('\n'))}>Take questions on these</button>}<button className="text" onClick={() => pick.current!.click()}>Change file</button></div>}
      </section>
      <ol className="deck">{slides.map((s, i) => <li key={i}><img src={s.image} alt={`Slide ${i + 1}`} loading="lazy" />{notes[i] ? <div><p className="allocation">Slide {i + 1} &middot; {notes[i].seconds} seconds</p><h3>{notes[i].point}</h3><p>{notes[i].fix}</p><p className="better">Say: {notes[i].say}</p></div> : <p className="soft">Slide {i + 1}</p>}</li>)}</ol></>}
  </>
}
