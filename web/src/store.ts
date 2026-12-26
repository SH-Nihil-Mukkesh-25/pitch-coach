/** Past sessions, kept in this browser only. Sound is never stored. */
import type { Coaching, Verdict } from './coach'
import type { Report, Word } from './voice'

export type Session = {
  id: number; kind: 'speak' | 'slides' | 'judge'; title: string; report: Report; words: Word[]
  coaching?: Coaching; verdict?: Verdict; perSlide?: { spent: number; planned: number }[]
}

const open = () => new Promise<IDBDatabase>((ok, no) => {
  const r = indexedDB.open('pitch-coach', 1)
  r.onupgradeneeded = () => r.result.createObjectStore('sessions', { keyPath: 'id' })
  r.onsuccess = () => ok(r.result)
  r.onerror = () => no(r.error)
})
async function run<T>(mode: IDBTransactionMode, f: (s: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await open()
  try {
    return await new Promise<T>((ok, no) => {
      const r = f(db.transaction('sessions', mode).objectStore('sessions'))
      r.onsuccess = () => ok(r.result)
      r.onerror = () => no(r.error)
    })
  } finally { db.close() }
}

export const save = (s: Session) => run('readwrite', t => t.put(s)).then(() => {}, () => {})
export const remove = (id: number) => run('readwrite', t => t.delete(id)).then(() => {}, () => {})
export const sessions = () => run('readonly', t => t.getAll() as IDBRequest<Session[]>).then(x => x.sort((a, b) => b.id - a.id), () => [] as Session[])
