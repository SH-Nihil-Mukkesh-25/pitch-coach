// Runs on the browser's audio thread. The Rust engine lives here, so measuring never stutters
// when the page is busy. Sound also goes to the page, which keeps it for playback and transcription.
const FIELDS = 9, BLOCK = 2048

class Voice extends AudioWorkletProcessor {
  constructor({ processorOptions: { module } }) {
    super()
    this.rust = new WebAssembly.Instance(module, {}).exports
    this.input = this.rust.pc_alloc(BLOCK * 4)
    this.numbers = this.rust.pc_alloc(FIELDS * 4)
    this.engine = this.rust.pc_new(sampleRate)
    this.block = new Float32Array(BLOCK)
    this.filled = 0
    this.on = true
    this.port.onmessage = ({ data }) => {
      if (data.type === 'hold') this.on = !data.value
      if (data.type === 'report') this.port.postMessage({ type: 'report', id: data.id, bytes: this.report(data.words) })
      if (data.type === 'end') { this.rust.pc_drop(this.engine); this.engine = 0 }
    }
  }
  // Memory can move when Rust asks for more, so look it up every time.
  floats(at, n) { return new Float32Array(this.rust.memory.buffer, at, n) }
  report(words) {
    const at = this.rust.pc_alloc(words.length || 4)
    new Uint8Array(this.rust.memory.buffer, at, words.length).set(words)
    const n = this.rust.pc_report(this.engine, at, words.length)
    const out = new Uint8Array(this.rust.memory.buffer, this.rust.pc_text(this.engine), n).slice()
    this.rust.pc_free(at, words.length || 4)
    return out
  }
  process([input]) {
    if (!this.engine) return false
    const sound = input[0]
    if (!sound || !this.on) return true
    this.block.set(sound, this.filled)
    this.filled += sound.length
    if (this.filled >= BLOCK) {
      this.filled = 0
      this.floats(this.input, BLOCK).set(this.block)
      this.rust.pc_push(this.engine, this.input, BLOCK)
      this.rust.pc_live(this.engine, this.numbers)
      const live = this.floats(this.numbers, FIELDS).slice(), pcm = this.block.slice()
      this.port.postMessage({ type: 'live', live, pcm }, [live.buffer, pcm.buffer])
    }
    return true
  }
}
registerProcessor('voice', Voice)
