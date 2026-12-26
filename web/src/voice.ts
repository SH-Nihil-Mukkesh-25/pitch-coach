/** The microphone, the Rust engine on the audio thread, and the recording. */

export type Live = {
  time: number; db: number; hz: number; speaking: boolean; silence: number
  wpm: number; melody: number; cue: number; run: number
}
export type Span = [from: number, to: number]
export type Report = {
  duration: number; speaking: number; wpm: number; wpmFrom: 'sound' | 'words'; syllables: number; hz: number
  melody: number; loudness: number; words: number; fillers: number; repeats: number; hedges: number
  score: number | null; parts: { name: PartName; score: number; weight: number }[]
  pauses: Span[]; flat: Span[]; faded: Span[]; marks: [word: number, kind: 'filler' | 'repeat' | 'hedge'][]
  pace: number[]; line: [db: number, semitones: number | null][]
}
export type PartName = 'pace' | 'melody' | 'pauses' | 'endings' | 'clean'
export type Word = { word: string; start: number; end: number }

/** Recordings are kept at the rate speech models use. */
export const KEEP_RATE = 16_000

let compiled: Promise<WebAssembly.Module> | undefined
export const loadEngine = () =>
  (compiled ??= fetch('/pitch_engine.wasm').then(async r => {
    if (!r.ok) throw new Error('The voice engine did not load. Check your connection and refresh.')
    return WebAssembly.compile(await r.arrayBuffer())
  }).catch(e => { compiled = undefined; throw e }))

export class Recorder {
  private chunks: Float32Array[] = []
  private kept = 0
  private carry = 0
  private waiting = new Map<number, (r: Report) => void>()
  private constructor(private ctx: AudioContext, private node: AudioWorkletNode, private mic: MediaStream) {}

  static async start(onLive: (l: Live) => void): Promise<Recorder> {
    if (!navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode)
      throw new Error('This browser cannot record. Try the latest Chrome, Edge, Safari or Firefox.')
    const [module, mic] = await Promise.all([loadEngine(), navigator.mediaDevices.getUserMedia({
      // Automatic volume would hide the very thing we measure. Echo removal keeps the judge's voice out.
      audio: { echoCancellation: true, autoGainControl: false, noiseSuppression: false, channelCount: 1 },
    }).catch(e => {
      throw new Error(e?.name === 'NotFoundError' ? 'No microphone found.' :
        'The microphone is blocked. Allow it from the icon next to the address, then try again.')
    })])
    const ctx = new AudioContext()
    try {
      await ctx.audioWorklet.addModule('/voice-worklet.js')
      const node = new AudioWorkletNode(ctx, 'voice', {
        numberOfOutputs: 0, channelCount: 1, channelCountMode: 'explicit', processorOptions: { module },
      })
      const rec = new Recorder(ctx, node, mic)
      node.port.onmessage = ({ data }) => {
        if (data.type === 'report') {
          rec.waiting.get(data.id)?.(JSON.parse(new TextDecoder().decode(data.bytes)))
          rec.waiting.delete(data.id)
          return
        }
        rec.keep(data.pcm)
        const [time, db, hz, speaking, silence, wpm, melody, cue, run] = data.live
        onLive({ time, db, hz, speaking: speaking > 0, silence, wpm, melody, cue, run })
      }
      ctx.createMediaStreamSource(mic).connect(node)
      await ctx.resume()
      return rec
    } catch (e) {
      mic.getTracks().forEach(t => t.stop())
      ctx.close()
      throw e
    }
  }

  /** Average neighbouring samples down to 16 kHz, carrying the remainder between blocks. */
  private keep(pcm: Float32Array) {
    const step = this.ctx.sampleRate / KEEP_RATE, out = new Float32Array(Math.ceil((pcm.length - this.carry) / step))
    let n = 0, at = this.carry
    for (; at < pcm.length; at += step) {
      const from = Math.floor(at), to = Math.min(pcm.length, Math.max(from + 1, Math.floor(at + step)))
      let sum = 0
      for (let i = from; i < to; i++) sum += pcm[i]!
      out[n++] = sum / (to - from)
    }
    this.carry = at - pcm.length
    this.chunks.push(out.subarray(0, n))
    this.kept += n
  }

  /** Stop listening for a moment, for example while the judge speaks. */
  hold(value: boolean) { this.node.port.postMessage({ type: 'hold', value }) }
  get seconds() { return this.kept / KEEP_RATE }

  sound(from = 0, to = Infinity): Float32Array {
    const a = Math.max(0, Math.floor(from * KEEP_RATE)), b = Math.min(this.kept, Math.floor(to * KEEP_RATE))
    const out = new Float32Array(Math.max(0, b - a))
    let at = 0
    for (const c of this.chunks) {
      const s = Math.max(a, at), e = Math.min(b, at + c.length)
      if (e > s) out.set(c.subarray(s - at, e - at), s - a)
      at += c.length
    }
    return out
  }

  report(words: Word[] = []): Promise<Report> {
    const id = Math.random(), text = words.map(w => `${w.start}\t${w.end}\t${w.word.replace(/\s+/g, ' ')}`).join('\n')
    return new Promise(done => {
      this.waiting.set(id, done)
      this.node.port.postMessage({ type: 'report', id, words: new TextEncoder().encode(text) })
    })
  }

  /** Turns the microphone light off at once. Reports still work until `close`. */
  stopMic() { this.mic.getTracks().forEach(t => t.stop()) }
  close() {
    this.stopMic()
    this.node.port.postMessage({ type: 'end' })
    setTimeout(() => this.ctx.close().catch(() => {}), 200)
  }
}

export function wav(sound: Float32Array): Blob {
  const v = new DataView(new ArrayBuffer(44 + sound.length * 2))
  const text = (at: number, s: string) => [...s].forEach((c, i) => v.setUint8(at + i, c.charCodeAt(0)))
  text(0, 'RIFF'); v.setUint32(4, 36 + sound.length * 2, true); text(8, 'WAVEfmt ')
  v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true)
  v.setUint32(24, KEEP_RATE, true); v.setUint32(28, KEEP_RATE * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true)
  text(36, 'data'); v.setUint32(40, sound.length * 2, true)
  sound.forEach((s, i) => v.setInt16(44 + i * 2, Math.max(-1, Math.min(1, s)) * 32767, true))
  return new Blob([v], { type: 'audio/wav' })
}
