import { useEffect, useState } from 'react'
import { ReportView } from './parts'
import { remove, sessions, type Session } from './store'

export function History() {
  const [all, setAll] = useState<Session[] | null>(null), [open, setOpen] = useState<Session | null>(null)
  useEffect(() => { sessions().then(setAll) }, [])
  if (open) return <>
    <div className="head top"><h1>{open.title}</h1><button onClick={() => setOpen(null)}>All sessions</button></div>
    {open.verdict && <p className="lead">{open.verdict.decision}</p>}
    <ReportView report={open.report} words={open.words} coaching={open.coaching} />
    <p><button className="text" onClick={async () => { await remove(open.id); setAll(await sessions()); setOpen(null) }}>Delete this session</button></p></>
  if (!all) return null
  const scored = all.filter(s => s.report.score !== null).slice(0, 20).reverse(), W = 600, H = 120
  const x = (i: number) => (scored.length < 2 ? W / 2 : 8 + (i / (scored.length - 1)) * (W - 16)), y = (v: number) => H - 8 - (v / 100) * (H - 16)
  return <>
    <section className="hero"><h1>{all.length ? 'How you are doing' : 'Nothing here yet.'}</h1><p>Every session you finish is kept here, on this device only. {!all.length && <a href="#speak">Do your first one</a>}</p></section>
    {scored.length > 1 && <figure className="trend"><svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Scores over time, from ${scored[0]!.report.score} to ${scored.at(-1)!.report.score}`}>
      <polyline points={scored.map((s, i) => `${x(i)},${y(s.report.score!)}`).join(' ')} />{scored.map((s, i) => <circle key={s.id} cx={x(i)} cy={y(s.report.score!)} r={i === scored.length - 1 ? 7 : 4} className={i === scored.length - 1 ? 'now' : ''} />)}</svg>
      <figcaption>Your last {scored.length} scores. The latest is {scored.at(-1)!.report.score}.</figcaption></figure>}
    <section>{all.length > 0 && <h2>Past sessions</h2>}<ul className="past">{all.map(s => <li key={s.id}><button onClick={() => setOpen(s)}><span><b>{s.title}</b><small>{new Date(s.id).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })}, {Math.round(s.report.duration)} seconds</small></span><strong>{s.report.score ?? 'Too short'}</strong></button></li>)}</ul></section>
  </>
}
