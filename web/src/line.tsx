/** Your voice as an ink line: height is pitch, thickness is loudness, gaps are pauses. */
import { useEffect, useRef } from 'react'
import type { Report, Span } from './voice'

type Point = [db: number, semitones: number | null]
const PER_S = 20, ROW = 92, REACH = 9

function useWidth(draw: (c: CanvasRenderingContext2D, w: number) => void, height: (w: number) => number, deps: unknown[]) {
  const ref = useRef<HTMLCanvasElement>(null)
  useEffect(() => {
    const el = ref.current!, dark = matchMedia('(prefers-color-scheme: dark)')
    const paint = () => {
      const w = el.parentElement!.clientWidth, h = height(w), d = Math.min(devicePixelRatio || 1, 2), c = el.getContext('2d')!
      if (!w) return
      if (el.width !== Math.round(w * d) || el.height !== Math.round(h * d)) { el.width = Math.round(w * d); el.height = Math.round(h * d); el.style.height = h + 'px' }
      c.setTransform(d, 0, 0, d, 0, 0)
      c.clearRect(0, 0, w, h)
      draw(c, w)
    }
    paint()
    const o = new ResizeObserver(paint)
    o.observe(el.parentElement!)
    dark.addEventListener('change', paint)
    return () => { o.disconnect(); dark.removeEventListener('change', paint) }
  }, deps)
  return ref
}
const colour = (name: string) => getComputedStyle(document.documentElement).getPropertyValue(name).trim()

function ink(c: CanvasRenderingContext2D, pts: Point[], x: (i: number) => number, mid: number, scale: number) {
  c.lineCap = 'round'
  c.strokeStyle = colour('--ink')
  let last = -9
  pts.forEach(([db, st], i) => {
    if (st === null) return
    const y = (s: number) => mid - Math.max(-REACH, Math.min(REACH, s)) * scale, before = pts[last]
    // Join across the short unvoiced sounds inside a word, but leave real pauses open.
    if (before && i - last <= 4) {
      c.lineWidth = i - last > 1 ? 1 : Math.max(1.4, Math.min(7, (db + 48) / 5))
      c.beginPath(); c.moveTo(x(last), y(before[1]!)); c.lineTo(x(i), y(st)); c.stroke()
    }
    last = i
  })
}

/** The last ten seconds, moving. Reads from a ref so React does not re-render 20 times a second. */
export function LiveLine({ points }: { points: { current: Point[] } }) {
  const frame = useRef(0)
  const draw = (c: CanvasRenderingContext2D, w: number) => {
    const n = 200, pts = points.current.slice(-n), pad = 14
    c.strokeStyle = colour('--rule'); c.lineWidth = 1
    c.beginPath(); c.moveTo(0, 80); c.lineTo(w, 80); c.stroke()
    ink(c, pts, i => pad + (i / n) * (w - 2 * pad), 80, 7)
    if (pts.length) {
      const [db, st] = pts[pts.length - 1]!, x = pad + (pts.length / n) * (w - 2 * pad)
      c.fillStyle = colour('--mark'); c.strokeStyle = colour('--ink'); c.lineWidth = 1.5
      c.beginPath(); c.arc(x, 80 - Math.max(-REACH, Math.min(REACH, st ?? 0)) * 7, Math.max(5, Math.min(13, (db + 60) / 3)), 0, 7); c.fill(); c.stroke()
    }
  }
  const ref = useWidth(draw, () => 160, [])
  useEffect(() => {
    const tick = () => {
      const el = ref.current
      if (el) {
        const d = Math.min(devicePixelRatio || 1, 2), c = el.getContext('2d')!
        c.setTransform(d, 0, 0, d, 0, 0); c.clearRect(0, 0, el.width, el.height); draw(c, el.width / d)
      }
      frame.current = requestAnimationFrame(tick)
    }
    tick()
    return () => cancelAnimationFrame(frame.current)
  }, [])
  return <div className="line"><canvas ref={ref} role="img" aria-label="Your voice, drawn as you speak" /></div>
}

export type Highlight = { span: Span; label: string }
export function VoiceLine({ report, highlights = [], at = null, onSeek, fit }: { fit?: boolean; report: Pick<Report, 'line' | 'duration'>; highlights?: Highlight[]; at?: number | null; onSeek?: (s: number) => void }) {
  const secs = (w: number) => fit ? report.duration : (w < 520 ? 12 : w < 800 ? 20 : 30)
  const rows = (w: number) => Math.max(1, Math.ceil(report.duration / secs(w)))
  const ref = useWidth((c, w) => {
    const per = secs(w), px = w / per, font = '500 13px "Schibsted Grotesk Variable", sans-serif'
    for (let r = 0; r < rows(w); r++) {
      const top = r * ROW, from = r * per
      for (const { span: [a, b] } of highlights) {
        const x = Math.max(0, (a - from) * px), e = Math.min(w, (b - from) * px)
        if (e > x) { c.fillStyle = colour('--wash'); c.fillRect(x, top + 12, Math.max(3, e - x), ROW - 32) }
      }
      ink(c, report.line.slice(from * PER_S, (from + per) * PER_S), i => (i / PER_S) * px, top + 42, 3.4)
      c.font = font; c.fillStyle = colour('--soft'); c.textAlign = 'left'
      c.fillText(`${Math.floor(from / 60)}:${String(from % 60).padStart(2, '0')}`, 0, top + ROW - 6)
    }
    if (at !== null) {
      const r = Math.floor(at / per)
      c.fillStyle = colour('--ink'); c.fillRect((at - r * per) * px, r * ROW + 8, 2, ROW - 26)
    }
  }, w => rows(w) * ROW, [report, highlights, at])
  return <div className="line"><canvas ref={ref} role="img" aria-label="Your voice line" style={{ cursor: onSeek ? 'pointer' : undefined }}
    onClick={onSeek && (e => {
      const b = e.currentTarget.getBoundingClientRect(), per = secs(b.width)
      onSeek(Math.min(report.duration, Math.floor((e.clientY - b.top) / ROW) * per + ((e.clientX - b.left) / b.width) * per))
    })} /></div>
}
