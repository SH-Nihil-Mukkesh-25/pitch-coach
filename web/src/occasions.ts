/** What someone is getting ready for. It sets the question, the time, who listens, and what the notes look for. */
import type { JudgeId } from './coach'
import { KINDS, type Kind } from './interviews'

export type Occasion = 'interview' | 'presentation' | 'pitch'
export const OCCASIONS: Record<Occasion, { name: string; line: string; judge: JudgeId; times: number[]; time: number; ask: string; example: string; untitled: string; coach: string }> = {
  interview: {
    name: 'Interview', line: 'Placements, internships, jobs', judge: 'interviewer', times: [60, 120, 180], time: 120,
    ask: '', example: '', untitled: 'Your answer',
    coach: 'They are practising a job interview answer. In "heard", say first whether they answered the question that was asked.',
  },
  presentation: {
    name: 'Presentation', line: 'Class, seminar, project review', judge: 'professor', times: [120, 180, 300], time: 180,
    ask: 'What is it about?', example: 'My final-year project', untitled: 'Your presentation',
    coach: 'They are a student practising a presentation. Look for a clear opening, one main idea, links between the parts, terms left unexplained, and a proper ending.',
  },
  pitch: {
    name: 'Pitch', line: 'Hackathon, startup, idea', judge: 'investor', times: [60, 120, 180, 300], time: 120,
    ask: 'What are you pitching?', example: 'An app for small shops', untitled: 'Your pitch',
    coach: 'They are practising a pitch. Look for who has the problem, proof that it works, and what they are asking for.',
  },
}

export type Plan = { occasion: Occasion; kind: Kind; question: string }
const KEY = 'pitch-coach-plan'
export function loadPlan(): Plan {
  try {
    const p = JSON.parse(localStorage.getItem(KEY) ?? '')
    if (Object.hasOwn(OCCASIONS, p.occasion) && typeof p.question === 'string' && p.question.trim()) return { occasion: p.occasion, kind: Object.hasOwn(KINDS, p.kind) ? p.kind : 'hr', question: p.question.slice(0, 200) }
  } catch { /* first visit, or storage is off */ }
  return { occasion: 'interview', kind: 'hr', question: KINDS.hr.questions[0]! }
}
export const savePlan = (p: Plan) => { try { localStorage.setItem(KEY, JSON.stringify(p)) } catch { /* it still works for this visit */ } }
