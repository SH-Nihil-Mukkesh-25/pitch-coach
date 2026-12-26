import { useCallback, useEffect, useRef, useState } from 'react'
import { Recorder, type Live } from './voice'

export const CUES = ['', 'You have gone quiet. Carry on.', 'Slow down a little.', 'Let your voice move more.', 'Speak up a bit.']
const REST: Live = { time: 0, db: -90, hz: 0, speaking: false, silence: 0, wpm: 0, melody: 0, cue: 0, run: 0 }

/** Microphone state shared by Speak, Slides and Judge. */
export function useRecorder(onLive?: (l: Live) => void) {
  const rec = useRef<Recorder | null>(null), points = useRef<[number, number | null][]>([]), heard = useRef<number[]>([])
  const [live, setLive] = useState(REST), [state, setState] = useState<'idle' | 'starting' | 'on'>('idle'), [error, setError] = useState('')
  const hook = useRef(onLive), shown = useRef(0)
  hook.current = onLive

  const start = useCallback(async () => {
    setError(''); setState('starting'); setLive(REST)
    points.current = []; heard.current = []; shown.current = 0
    rec.current?.close(); rec.current = null
    try {
      rec.current = await Recorder.start(l => {
        if (l.hz) heard.current.push(l.hz)
        const mid = [...heard.current.slice(-400)].sort((a, b) => a - b)[Math.floor(Math.min(400, heard.current.length) / 2)] || l.hz
        points.current.push([l.db, l.hz ? 12 * Math.log2(l.hz / mid) : null])
        if (points.current.length > 400) points.current.splice(0, 200)
        if (l.time - shown.current > 0.24) { shown.current = l.time; setLive(l) }
        hook.current?.(l)
      })
      scrollTo(0, 0) // The recording screen is shorter than the page it replaces.
      setState('on')
      return true
    } catch (e) { setError((e as Error).message); setState('idle'); return false }
  }, [])
  const stop = useCallback(() => { rec.current?.stopMic(); setState('idle') }, [])
  useEffect(() => () => rec.current?.close(), [])
  // Keep a phone's screen on while recording.
  useEffect(() => {
    if (state !== 'on') return
    let lock: WakeLockSentinel | undefined
    navigator.wakeLock?.request('screen').then(l => (lock = l), () => {})
    return () => { lock?.release().catch(() => {}) }
  }, [state])
  return { rec, points, live, state, error, start, stop }
}
