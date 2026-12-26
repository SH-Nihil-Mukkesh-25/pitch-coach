import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { check, PROVIDERS, saveAccess, type Access, type ProviderId } from './ai'
import { clock, type Answer, type Coaching } from './coach'
import { VoiceLine, type Highlight } from './line'
import { KINDS, nextQuestion, type Kind, type Question } from './interviews'
import { wav, type Live, type PartName, type Report, type Word } from './voice'

export function KindPicker({ value, onPick }: { value: Kind; onPick: (k: Kind) => void }) {
  return <label className="field kind">Which interview?<select value={value} onChange={e => onPick(e.target.value as Kind)}>{(Object.keys(KINDS) as Kind[]).map(k => <option key={k} value={k}>{KINDS[k].name}</option>)}</select><small>{KINDS[value].line}</small></label>
}

/** The question being answered: take another, or type your own. */
export function QuestionCard({ list, value, onChange }: { list: Question[]; value: string; onChange: (q: string) => void }) {
  const [own, setOwn] = useState(false), box = useRef<HTMLInputElement>(null), now = list.find(x => x.q === value)
  const typing = own || !now
  return <div className="card">
    {typing ? <label className="field">Your question<input ref={box} value={value} onChange={e => onChange(e.target.value)} maxLength={240} placeholder="Why this company?" /></label>
      : <><p className="question" aria-live="polite">{value}</p>{now.from && <p className="soft">{now.job ? 'From the job' : 'From your resume'}: “{now.from}”</p>}</>}
    <div className="row"><button onClick={() => { setOwn(false); onChange(nextQuestion(list, value)) }}>{typing ? 'Pick one for me' : 'Another question'}</button>
      {!typing && <button className="text" onClick={() => { setOwn(true); onChange(''); setTimeout(() => box.current?.focus()) }}>Type my own</button>}</div>
  </div>
}

/** How well the question was answered, part by part, and a better answer built from their own facts. */
export function AnswerView({ answer: a }: { answer: Answer }) {
  return <section><h2>Did you answer it?</h2><p className="lead"><b className={'mark' + (a.score < 6 ? ' hot' : '')}>{a.score} out of 10.</b> {a.why}</p>
    <ul className="has">{a.parts.map(p => <li key={p.name} className={p.there ? 'yes' : 'no'}><b>{p.name}</b><span>{p.there ? 'There.' : 'Missing.'} {p.note}</span></li>)}</ul>
    <h3>A stronger answer, from your own facts</h3><p className="better">{a.stronger}</p>{/\[.+?\]/.test(a.stronger) && <p className="soft">Fill the [brackets] yourself. You did not mention those facts, so check the rest too.</p>}</section>
}

export const Problem = ({ children }: { children: ReactNode }) => children ? <p className="problem" role="alert">{children}</p> : null
export const Busy = ({ children }: { children: ReactNode }) => <p className="busy" role="status"><i />{children}</p>

export function KeyDialog({ open, access, onClose, onSave }: { open: boolean; access: Access | null; onClose: () => void; onSave: (a: Access | null) => void }) {
  const ref = useRef<HTMLDialogElement>(null)
  const [provider, setProvider] = useState<ProviderId>(access?.provider ?? 'groq'), [key, setKey] = useState(''), [keep, setKeep] = useState(false)
  const [busy, setBusy] = useState(false), [error, setError] = useState(''), p = PROVIDERS[provider]
  useEffect(() => { if (open) { ref.current?.showModal(); setKey(''); setError('') } else ref.current?.close() }, [open])
  return <dialog ref={ref} onClose={onClose} onClick={e => e.target === ref.current && onClose()} aria-labelledby="keyh">
    <form onSubmit={async e => {
      e.preventDefault(); setBusy(true); setError('')
      try { const a = await check(provider, key.trim()); saveAccess(a, keep); onSave(a); onClose() }
      catch (x) { setError((x as Error).message) }
      setBusy(false)
    }}>
      <h2 id="keyh">Use your own AI key</h2>
      <p>Your key goes from this page straight to {p.name}, and nowhere else. There is no Pitch Coach server that could see it.</p>
      <fieldset className="seg"><legend className="sr">AI company</legend>
        {(Object.keys(PROVIDERS) as ProviderId[]).map(id => <label key={id}><input type="radio" name="p" checked={provider === id} onChange={() => setProvider(id)} /><span>{PROVIDERS[id].name}</span></label>)}
      </fieldset>
      <p className="soft">{p.note} <a href={p.keys} target="_blank" rel="noopener noreferrer">Get a key</a></p>
      <label className="field">API key<input type="password" value={key} onChange={e => setKey(e.target.value)} placeholder={p.starts + '…'} autoComplete="off" spellCheck={false} required /></label>
      <label className="tick"><input type="checkbox" checked={keep} onChange={e => setKeep(e.target.checked)} />Remember it on this device. Otherwise it is forgotten when you close the tab.</label>
      <Problem>{error}</Problem>
      <div className="row"><button className="main" disabled={busy || !key.trim()}>{busy ? 'Checking…' : 'Save key'}</button>
        <button type="button" onClick={onClose}>Cancel</button>
        {access && <button type="button" className="text" onClick={() => { saveAccess(null, false); onSave(null); onClose() }}>Remove my {PROVIDERS[access.provider].name} key</button>}</div>
    </form>
  </dialog>
}

/** The three numbers that matter while talking. A yellow one needs attention. */
export function Gauges({ live }: { live: Live }) {
  const ready = live.wpm > 0
  return <dl className="gauges">
    <div className={ready && live.wpm > 185 ? 'hot' : ''}><dt>Pace</dt><dd>{ready ? Math.round(live.wpm / 5) * 5 : '–'}<small> words a minute</small></dd></div>
    <div className={ready && live.melody < 1.3 ? 'hot' : ''}><dt>Melody</dt><dd>{ready ? live.melody.toFixed(1) : '–'}<small> semitones</small></dd></div>
    <div className={live.time > 1 && live.silence > 3 ? 'hot' : ''}><dt>Quiet for</dt><dd>{live.silence > 0.4 && live.time > 1 ? live.silence.toFixed(1) : '0'}<small> seconds</small></dd></div>
  </dl>
}

const PARTS: Record<PartName, { name: string; now: (r: Report) => string; aim: string }> = {
  pace: { name: 'Pace', now: r => `${r.wpm} words a minute`, aim: '120 to 165 is easy to follow' },
  melody: { name: 'Melody', now: r => `${r.melody.toFixed(1)} semitones of movement`, aim: 'under 2.4 starts to sound flat' },
  pauses: { name: 'Pauses', now: r => { const long = r.pauses.filter(([a, b]) => b - a > 3).length; const quiet = r.pauses.reduce((n, [a, b]) => n + b - a, 0); return `${r.pauses.length} pauses, ${Math.round((100 * quiet) / (quiet + r.speaking || 1))}% of the time${long ? `, ${long} too long` : ''}` }, aim: '10 to 28% silence gives people time to think' },
  endings: { name: 'Endings', now: r => r.faded.length ? `${r.faded.length} sentences faded out` : 'every sentence landed', aim: 'the last word should be heard' },
  clean: { name: 'Clean words', now: r => `${r.fillers} fillers, ${r.repeats} repeats`, aim: 'about 1 in every 100 words is fine' },
}

export function ReportView({ report: r, words, sound, coaching, last }: { report: Report; words: Word[]; sound?: Float32Array; coaching?: Coaching; last?: Report | null }) {
  const audio = useRef<HTMLAudioElement>(null), [at, setAt] = useState<number | null>(null), [playing, setPlaying] = useState(false)
  const url = useMemo(() => (sound?.length ? URL.createObjectURL(wav(sound)) : ''), [sound])
  useEffect(() => () => { if (url) URL.revokeObjectURL(url) }, [url])
  useEffect(() => {
    if (!playing) return
    let f = 0
    const tick = () => { setAt(audio.current?.currentTime ?? 0); f = requestAnimationFrame(tick) }
    tick()
    return () => cancelAnimationFrame(f)
  }, [playing])
  const seek = url ? (s: number) => { const a = audio.current!; a.currentTime = Math.max(0, s); setAt(s); a.play() } : undefined
  const highlights = useMemo<Highlight[]>(() => [
    ...r.flat.map(span => ({ span, label: 'flat' })), ...r.faded.map(([, b]) => ({ span: [Math.max(0, b - 0.7), b] as [number, number], label: 'faded' })),
    ...r.pace.flatMap((w, i) => (w > 185 ? [{ span: [i * 10, Math.min(r.duration, i * 10 + 10)] as [number, number], label: 'fast' }] : [])),
  ], [r])
  const marks = new Map(r.marks), quoted = new Map<number, number>()
  coaching?.notes.forEach((n, k) => { for (let i = n.from; i <= n.to; i++) quoted.set(i, k + 1) })
  const kinds = [...new Set(highlights.map(h => h.label))]

  return <>
    <section className="result">
      <div className="score"><h2>Delivery score</h2>{r.score === null
        ? <><strong>Too short to score</strong><p>Talk for at least 15 seconds and you will get one.</p></>
        : <><strong><b>{r.score}</b><small> out of 100</small></strong>{last?.score != null && <p>{r.score === last.score ? 'Same as last time' : `${Math.abs(r.score - last.score)} ${r.score > last.score ? 'better' : 'lower'} than last time`}</p>}</>}
      </div>
      <table><caption className="sr">How the score is made up</caption><tbody>{r.parts.map(p => <tr key={p.name} className={p.score < 60 ? 'hot' : ''}>
        <th scope="row">{PARTS[p.name].name}</th><td>{PARTS[p.name].now(r)}<small>{PARTS[p.name].aim}</small></td><td className="n">{p.score}</td></tr>)}</tbody></table>
    </section>

    <section className="playback"><div className="head"><h2>Your voice</h2>
      {url && <button onClick={() => (playing ? audio.current!.pause() : audio.current!.play())}>{playing ? 'Pause' : 'Play it back'}</button>}</div>
      <VoiceLine report={r} highlights={highlights} at={at} onSeek={seek} />
      <p className="soft">Height is pitch, thickness is loudness, gaps are pauses.{kinds.length > 0 && <> Marked: {kinds.map(k => ({ flat: 'flat stretches', faded: 'endings that faded', fast: 'rushed parts' })[k]).join(', ')}.</>}{seek && ' Tap the line to hear that moment.'}</p>
      {url && <details><summary>Audio controls</summary><audio controls controlsList="nodownload noremoteplayback" aria-label="Your recording" ref={audio} src={url} onPlay={() => setPlaying(true)} onPause={() => setPlaying(false)} onEnded={() => { setPlaying(false); setAt(null) }} /></details>}
    </section>

    {coaching?.answer && <AnswerView answer={coaching.answer} />}
    {coaching && <section><h2>What to work on</h2><p className="lead">{coaching.heard}</p>
      <ol className="notes">{coaching.notes.map((n, i) => <li key={i}>
        <p>{n.say}</p><button className="quote" disabled={!seek} onClick={() => seek?.(n.start - 0.3)}>“{n.quote}” <span>{clock(n.start)}</span></button>
        {n.better && <p className="better">Try: {n.better}</p>}</li>)}</ol>
      {coaching.missing && <p><strong>Never said:</strong> {coaching.missing}</p>}</section>}

    {words.length > 0 && <section><h2>What you said</h2>
      <p className="words">{words.map((w, i) => <span key={i} className={marks.has(i) ? 'm-' + marks.get(i) : quoted.has(i) ? 'q' : undefined} title={marks.get(i)} onClick={() => seek?.(w.start - 0.1)}>{w.word} </span>)}</p>
      <p className="soft">Yellow is a filler or a repeat. Dotted is a hedge, like “maybe”. {coaching ? 'Underlined is quoted in the notes.' : ''}</p></section>}
  </>
}
