import { useEffect, useRef, useState } from 'react'
import type { Access } from './ai'
import { EMPTY, KINDS, prepare, questionsFor, type Prep as Papers, type Sheet } from './interviews'
import type { Plan } from './occasions'
import { Busy, KindPicker, Problem } from './parts'
import { readResume } from './resume'
import { sessions, type Session } from './store'

export function Prep({ access, needKey, plan, setPlan, prep, setPrep }: { access: Access | null; needKey: () => void; plan: Plan; setPlan: (p: Plan) => void; prep: Papers; setPrep: (p: Papers) => void }) {
  const [busy, setBusy] = useState(''), [problem, setProblem] = useState(''), [over, setOver] = useState(false), [paste, setPaste] = useState(false), [past, setPast] = useState<Session[]>([])
  const pick = useRef<HTMLInputElement>(null), kind = plan.kind, k = KINDS[kind], sheet = prep.sheets[kind], list = questionsFor(kind, prep), ready = !!(prep.resume || prep.job.trim())
  useEffect(() => { sessions().then(setPast) }, [])
  // New papers mean the old questions no longer fit.
  const papers = (p: Partial<Papers>) => { setPrep({ ...prep, ...p, sheets: {} }); setPlan({ ...plan, question: k.questions[0]! }) }

  const load = async (f?: File) => {
    if (!f) return
    setProblem(''); setBusy('Reading your resume')
    try { papers({ resume: { name: f.name, text: await readResume(f, access) } }); setPaste(false) } catch (e) { setProblem((e as Error).message) }
    setBusy('')
  }
  const make = async (more: boolean) => {
    if (!access) { needKey(); return }
    setProblem(''); setBusy(more ? 'Thinking of harder ones' : 'Reading it the way an interviewer would')
    try {
      const got = await prepare(access, kind, prep, more ? list : [])
      const next: Sheet = more && sheet ? { ...sheet, questions: [...sheet.questions, ...got.questions] } : got
      setPrep({ ...prep, sheets: { ...prep.sheets, [kind]: next } })
      setPlan({ ...plan, occasion: 'interview', question: got.questions[0]!.q })
    } catch (e) { setProblem((e as Error).message) }
    setBusy('')
  }
  const practise = (question: string) => { setPlan({ ...plan, occasion: 'interview', question }); location.hash = 'speak' }
  const best = (q: string) => past.filter(s => s.title === q && s.coaching?.answer).reduce<number | null>((n, s) => Math.max(n ?? 0, s.coaching!.answer!.score), null)
  const done = list.filter(x => past.some(s => s.title === x.q)).length

  return <>
    <section className="hero"><h1>Know what they will ask.</h1>
      <p>Add your resume and the job. You get the questions an interviewer would ask you, where they will push, and an honest way to answer.</p></section>
    <section className="start preparation">
      <KindPicker value={kind} onPick={kind => setPlan({ ...plan, kind, occasion: 'interview', question: questionsFor(kind, prep)[0]!.q })} />
      <div className="papers">
        <div><h2>Your resume</h2>
          {prep.resume
            ? <><p className="file"><b>{prep.resume.name}</b><span className="soft">{prep.resume.text.split(/\s+/).length} words read</span></p>
              <div className="row"><button onClick={() => pick.current!.click()}>Change it</button><button className="text" onClick={() => papers({ resume: null })}>Remove</button></div></>
            : paste ? <Pasted onDone={text => { papers({ resume: { name: 'Pasted resume', text } }); setPaste(false) }} onBack={() => setPaste(false)} />
              : <><button className={'drop small' + (over ? ' over' : '')} disabled={!!busy} onClick={() => pick.current!.click()} onDragOver={e => { e.preventDefault(); setOver(true) }} onDragLeave={() => setOver(false)} onDrop={e => { e.preventDefault(); setOver(false); load(e.dataTransfer.files[0]) }}><b>Add your resume</b><span>PDF, Word or text</span></button>
                <button className="text" onClick={() => setPaste(true)}>Paste it instead</button></>}
          <input ref={pick} type="file" accept=".pdf,.docx,.txt" hidden onChange={e => { load(e.target.files?.[0]); e.target.value = '' }} /></div>
        <div><h2>The job <span>Optional</span></h2>
          <textarea aria-label="The job" value={prep.job} onChange={e => papers({ job: e.target.value })} maxLength={8000} rows={6} placeholder="Paste the job post, or just write “Backend intern, Python”" /></div>
      </div>
      {ready && <label className="tick"><input type="checkbox" checked={prep.keep} onChange={e => setPrep({ ...prep, keep: e.target.checked })} />Remember these on this device. Otherwise they are forgotten when you close the tab.</label>}
      <Problem>{problem}</Problem>
      {busy ? <Busy>{busy}</Busy> : !sheet && <button className="main big" disabled={!ready && !!access} onClick={() => make(false)}>{access ? 'Make my questions' : 'Add your key to make my questions'}</button>}
      <p className="soft">Your file is read on this device. Phone numbers, emails and links are taken out before any text goes to your AI account.</p>
      {ready && <button className="text" onClick={() => papers(EMPTY)}>Clear everything here</button>}
    </section>

    {sheet && <section className="two"><div><h2>In your favour</h2><ul>{sheet.strong.map(x => <li key={x}>{x}</li>)}</ul></div>
      <div><h2>Where they will push</h2><ul className="gaps">{sheet.gaps.map(x => <li key={x.gap}><b>{x.gap}</b><p className="better">{x.say}</p></li>)}</ul></div></section>}

    <section className="questions"><div className="head"><h2>{sheet ? 'Your questions' : 'Common questions'}</h2><span className="soft">{done} of {list.length} practised</span></div>
      <ol className="asks">{list.map(x => <li key={x.q}><button onClick={() => practise(x.q)}><span><b>{x.q}</b>{(x.from || x.why) && <small>{x.from ? <>{x.job ? 'From the job' : 'From your resume'}: “{x.from}”</> : x.why}</small>}</span><strong>{best(x.q) !== null ? `${best(x.q)}/10` : 'Practise'}</strong></button></li>)}</ol>
      <div className="row after"><button className="main" onClick={() => { setPlan({ ...plan, occasion: 'interview', question: list[0]!.q }); location.hash = 'judge' }}>Sit the whole interview</button>
        {sheet && !busy && <button onClick={() => make(true)}>More questions</button>}</div></section>
  </>
}

function Pasted({ onDone, onBack }: { onDone: (text: string) => void; onBack: () => void }) {
  const [text, setText] = useState('')
  return <><textarea aria-label="Your resume" autoFocus value={text} onChange={e => setText(e.target.value)} maxLength={20000} rows={6} placeholder="Paste the text of your resume" />
    <div className="row"><button disabled={text.trim().length < 80} onClick={() => onDone(text.trim())}>Use this</button><button className="text" onClick={onBack}>Back</button></div></>
}
