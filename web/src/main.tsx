import '@fontsource-variable/schibsted-grotesk'
import { StrictMode, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { loadAccess, PROVIDERS } from './ai'
import { History } from './history'
import { loadPrep, savePrep, type Prep as Papers } from './interviews'
import { Judge } from './judge'
import { loadPlan, savePlan, type Plan } from './occasions'
import { KeyDialog } from './parts'
import { Prep } from './prep'
import { Slides } from './slidesview'
import { Speak } from './speak'
import './style.css'

const TABS = { speak: 'Speak', prep: 'Prep', judge: 'Q&A', slides: 'Slides', history: 'History' } as const
type Tab = keyof typeof TABS
const here = (): Tab => { const t = location.hash.slice(1); return t in TABS ? (t as Tab) : 'speak' }

function App() {
  const [tab, setTab] = useState(here), [access, setAccess] = useState(loadAccess), [keys, setKeys] = useState(false)
  const [deck, setDeck] = useState(''), [plan, setPlanState] = useState(loadPlan)
  const [prep, setPrepState] = useState(loadPrep), setPrep = (p: Papers) => { setPrepState(p); savePrep(p) }
  const setPlan = (p: Plan) => { setPlanState(p); if (p.question.trim()) savePlan(p) }
  useEffect(() => { const f = () => { setTab(here()); scrollTo(0, 0) }; addEventListener('hashchange', f); return () => removeEventListener('hashchange', f) }, [])
  const common = { access, needKey: () => setKeys(true), plan, setPlan, prep }
  return <>
    <header><a className="logo" href="#speak"><img src="/icon.svg" alt="" width="30" height="30" />Pitch Coach</a>
      <nav aria-label="Main">{(Object.keys(TABS) as Tab[]).map(t => <a key={t} href={'#' + t} aria-current={tab === t ? 'page' : undefined}>{TABS[t]}</a>)}</nav>
      <button className="key" onClick={() => setKeys(true)}>{access ? `${PROVIDERS[access.provider].name} key added` : 'Add your key'}</button></header>
    <main>
      {tab === 'speak' && <Speak {...common} />}
      {tab === 'prep' && <Prep {...common} setPrep={setPrep} />}
      {tab === 'judge' && <Judge {...common} deck={deck} clearDeck={() => setDeck('')} />}
      {tab === 'slides' && <Slides {...common} face={d => { setDeck(d); location.hash = 'judge' }} />}
      {tab === 'history' && <History />}
    </main>
    <footer><p>Free, with the code in the open. No login, no tracking. Your recordings stay on this device; sound and slides only go to the AI account you add.</p>
      <p><a href="https://github.com/SH-Nihil-Mukkesh-25/pitch-coach">Code on GitHub</a></p></footer>
    <KeyDialog open={keys} access={access} onClose={() => setKeys(false)} onSave={setAccess} />
  </>
}
createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>)
