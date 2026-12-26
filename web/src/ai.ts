/** Talks to the visitor's own AI account, straight from this page. There is no server of ours. */
import { wav, type Span, type Word } from './voice'

export const PROVIDERS = {
  groq: {
    name: 'Groq', base: 'https://api.groq.com/openai/v1', keys: 'https://console.groq.com/keys', starts: 'gsk_',
    note: 'Has a free plan, and it is the fastest for the judge.',
    speech: ['whisper-large-v3-turbo', 'whisper-large-v3'],
    text: ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b', 'llama-3.3-70b-versatile'],
    vision: ['qwen/qwen3.8-27b'], images: 4,
  },
  openai: {
    name: 'OpenAI', base: 'https://api.openai.com/v1', keys: 'https://platform.openai.com/api-keys', starts: 'sk-',
    note: 'Needs billing turned on.',
    speech: ['whisper-1'], // The one with word timings.
    text: ['gpt-5-mini', 'gpt-4.1-mini', 'gpt-4o-mini'],
    vision: ['gpt-5-mini', 'gpt-4.1-mini', 'gpt-4o-mini'], images: 8,
  },
} as const
export type ProviderId = keyof typeof PROVIDERS
export type Access = { provider: ProviderId; key: string; models: string[] }

const SLOT = 'pitch-coach-key'
/** By default the key is gone when the tab closes. It is only kept if the visitor asks. */
export function loadAccess(): Access | null {
  for (const s of [sessionStorage, localStorage]) try {
    const a = JSON.parse(s.getItem(SLOT) ?? 'null')
    if (a?.key && a.provider in PROVIDERS) return a
  } catch { /* storage can be turned off */ }
  return null
}
export function saveAccess(a: Access | null, keep: boolean) {
  try {
    sessionStorage.removeItem(SLOT); localStorage.removeItem(SLOT)
    if (a) (keep ? localStorage : sessionStorage).setItem(SLOT, JSON.stringify(a))
  } catch { /* it still works until the page closes */ }
}

async function call(a: Pick<Access, 'provider' | 'key'>, path: string, init: RequestInit = {}): Promise<Response> {
  const p = PROVIDERS[a.provider]
  for (let tries = 0; ; tries++) {
    let r: Response
    try {
      r = await fetch(p.base + path, {
        ...init, headers: { ...init.headers, Authorization: `Bearer ${a.key}` },
        signal: AbortSignal.any([AbortSignal.timeout(90_000), ...(init.signal ? [init.signal] : [])]),
      })
    } catch (e) {
      if (init.signal?.aborted) throw e
      throw new Error(`Could not reach ${p.name}. Check your connection, or an ad blocker may be in the way.`)
    }
    if (r.ok) return r
    const said: string = (await r.json().catch(() => null))?.error?.message ?? ''
    if ((r.status === 429 || r.status >= 500) && tries < 2) {
      const wait = Number(r.headers.get('retry-after')) || 2 * (tries + 1)
      if (wait <= 12) { await new Promise(d => setTimeout(d, wait * 1000)); continue }
    }
    if (r.status === 401) throw new Error(`${p.name} did not accept this key. Copy it again, or make a new one.`)
    if (r.status === 429) throw new Error(`Your ${p.name} account has hit its limit for now. Wait a minute and try again.`)
    throw new Error(`${p.name} said no: ${said.slice(0, 180) || r.status}`)
  }
}

export async function check(provider: ProviderId, key: string): Promise<Access> {
  const r = await (await call({ provider, key }, '/models')).json()
  return { provider, key, models: (r.data ?? []).map((m: { id: string }) => m.id) }
}

const pick = (a: Access, kind: 'speech' | 'text' | 'vision') => {
  const wanted: readonly string[] = PROVIDERS[a.provider][kind]
  return wanted.find(m => a.models.includes(m)) ?? wanted[0]!
}

// Speech models tidy up "um" unless the prompt shows them that hesitation is welcome.
const KEEP_FILLERS = 'Umm, let me think, like, hmm... Okay, uh, so basically, you know, I mean, kind of.'

/** `spoken` are the stretches where the engine heard a voice. Words outside them were made up by the model. */
export async function transcribe(a: Access, sound: Float32Array, spoken: Span[] | null, offset = 0): Promise<Word[]> {
  const form = new FormData()
  form.set('file', wav(sound), 'pitch.wav')
  form.set('model', pick(a, 'speech'))
  form.set('response_format', 'verbose_json')
  form.append('timestamp_granularities[]', 'word')
  form.set('language', 'en'); form.set('temperature', '0'); form.set('prompt', KEEP_FILLERS)
  const r = await (await call(a, '/audio/transcriptions', { method: 'POST', body: form })).json()
  const words: Word[] = (r.words ?? []).map((w: Word) => ({ word: String(w.word).trim(), start: +w.start, end: +w.end })).filter((w: Word) => w.word)
  return punctuate(words, r.text ?? '')
    .filter(w => !spoken || spoken.some(([x, y]) => (w.start + w.end) / 2 > x - 0.4 && (w.start + w.end) / 2 < y + 0.4))
    .map(w => ({ ...w, start: w.start + offset, end: w.end + offset }))
}

/** Timed words come without punctuation. Copy it over from the plain text, where the two line up. */
export function punctuate(words: Word[], text: string): Word[] {
  const bare = (s: string) => s.toLowerCase().replace(/[^\p{L}\p{N}]/gu, ''), tokens = text.split(/\s+/).filter(Boolean)
  let at = 0
  return words.map(w => {
    for (let j = at; j < Math.min(at + 4, tokens.length); j++)
      if (bare(tokens[j]!) === bare(w.word)) { at = j + 1; return { ...w, word: tokens[j]! } }
    return w
  })
}

type Part = { type: 'text'; text: string } | { type: 'image_url'; image_url: { url: string } }
export async function ask<T>(a: Access, o: { system: string; user: string | Part[]; ok: (x: any) => T | null; signal?: AbortSignal; quick?: boolean }): Promise<T> {
  const model = pick(a, typeof o.user === 'string' ? 'text' : 'vision')
  const messages: object[] = [{ role: 'system', content: o.system }, { role: 'user', content: o.user }]
  for (let tries = 0; tries < 2; tries++) {
    const body: Record<string, unknown> = { model, messages, response_format: { type: 'json_object' } }
    if (/gpt-oss|gpt-5/.test(model)) body.reasoning_effort = 'low'
    else body.temperature = 0.4
    const r = await (await call(a, '/chat/completions', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: o.signal,
    })).json()
    const raw: string = r.choices?.[0]?.message?.content ?? ''
    try {
      const good = o.ok(JSON.parse(raw.slice(raw.indexOf('{'), raw.lastIndexOf('}') + 1)))
      if (good) return good
    } catch { /* ask again below */ }
    messages.push({ role: 'assistant', content: raw }, { role: 'user', content: 'That did not match the JSON format I asked for. Reply again with only that JSON.' })
  }
  throw new Error('The AI gave an answer that made no sense, twice. Try once more.')
}
