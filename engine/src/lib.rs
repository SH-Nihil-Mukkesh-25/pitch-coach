//! Pitch Coach voice engine.
//!
//! The website loads this as WebAssembly inside an AudioWorklet. The Flutter app loads the same
//! code as a native library through dart:ffi. Both speak the small C interface at the bottom,
//! so a recording gets the same numbers on a phone and in a browser. No dependencies.

pub mod dsp;
pub mod score;
pub mod voice;
pub mod words;

use dsp::{Analyser, Frame};
use std::fmt::Write;
use voice::{Span, FPS, SYLLABLES_PER_WORD};
use words::Mark;

/// Something worth telling the speaker right now.
#[repr(u8)]
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Cue {
    None = 0,
    Silent = 1,
    Fast = 2,
    Flat = 3,
    Quiet = 4,
}

pub struct Engine {
    analyser: Analyser,
    frames: Vec<Frame>,
    out: String,
    live: Live,
}

#[derive(Clone, Copy, Default, Debug)]
pub struct Live {
    pub time: f32,
    pub db: f32,
    pub hz: f32,
    pub speaking: bool,
    /// Seconds since the voice stopped.
    pub silence: f32,
    /// Rough words per minute over the last 10 seconds.
    pub wpm: f32,
    /// Pitch movement over the last 10 seconds, in semitones.
    pub melody: f32,
    pub cue: u8,
    level: f32,
    last_voice: usize,
    /// Seconds of speech since the last real pause.
    pub run: f32,
    refreshed: usize,
}

impl Engine {
    pub fn new(input_rate: f32) -> Self {
        Self {
            analyser: Analyser::new(input_rate.clamp(8_000.0, 192_000.0)),
            frames: Vec::new(),
            out: String::new(),
            live: Live { level: -38.0, ..Default::default() },
        }
    }

    pub fn push(&mut self, samples: &[f32]) {
        let from = self.frames.len();
        self.analyser.push(samples, &mut self.frames);
        for i in from..self.frames.len() {
            let f = self.frames[i];
            let l = &mut self.live;
            if f.db > l.level {
                if (i - l.last_voice) as f32 / FPS >= voice::PAUSE_S {
                    l.run = 0.0;
                }
                l.last_voice = i;
                l.run += 1.0 / FPS;
            }
        }
        let n = self.frames.len();
        if n == 0 {
            return;
        }
        // Wider measurements refresh four times a second.
        if n - self.live.refreshed >= 25 {
            self.live.refreshed = n;
            self.refresh();
        }
        let f = self.frames[n - 1];
        let l = &mut self.live;
        l.time = n as f32 / FPS;
        l.db = f.db;
        l.silence = (n - 1 - l.last_voice) as f32 / FPS;
        l.speaking = l.silence < 0.2 && l.last_voice > 0;
        l.hz = if f.db > l.level { f.hz } else { 0.0 };
    }

    fn refresh(&mut self) {
        let n = self.frames.len();
        if let Some(level) = voice::speech_level(&self.frames[n.saturating_sub(3000)..]) {
            self.live.level = level;
        }
        let level = self.live.level;
        let recent = &self.frames[n.saturating_sub(1000)..];
        let talk = recent.iter().filter(|f| f.db > level).count() as f32 / FPS;
        let l = &mut self.live;
        l.wpm = 0.0;
        l.melody = 0.0;
        if talk > 2.0 {
            let v = voice::analyse(recent);
            // Count the gaps between words but not the long pauses.
            l.wpm = 60.0 * v.syllables.len() as f32 / SYLLABLES_PER_WORD / v.speaking.max(1.0);
            l.melody = v.melody;
        }
        let silence = (n - 1 - l.last_voice) as f32 / FPS;
        l.cue = if l.last_voice > 0 && silence > 3.0 {
            Cue::Silent
        } else if talk > 6.0 && l.wpm > 190.0 {
            Cue::Fast
        } else if talk > 7.0 && l.melody < 1.3 {
            Cue::Flat
        } else if talk > 4.0 && voice_level(recent, level) < -44.0 {
            Cue::Quiet
        } else {
            Cue::None
        } as u8;
    }

    pub fn live(&self) -> Live {
        self.live
    }

    pub fn voice(&self) -> voice::Voice {
        voice::analyse(&self.frames)
    }

    /// The full result as JSON. `transcript` holds `start<TAB>end<TAB>word` lines and may be empty.
    pub fn report(&mut self, transcript: &str) -> &str {
        let v = voice::analyse(&self.frames);
        let w = words::parse(transcript);
        let m = words::marks(&w);
        let heard = v.syllables.len() as f32 / SYLLABLES_PER_WORD;
        let first = v.phrases.first().map_or(0.0, |p| p.from);
        let last = v.phrases.last().map_or(0.0, |p| p.to);
        // Dead air over 3 seconds is judged under pauses, so it should not also slow the pace.
        let dead: f32 = v.pauses.iter().map(|p| (p.len() - 3.0).max(0.0)).sum();
        let minutes = ((last - first - dead) / 60.0).max(1e-3);
        let n = if w.is_empty() { heard } else { w.len() as f32 };
        let wpm = if v.speaking > 1.0 { n / minutes } else { 0.0 };
        let (fillers, repeats, hedges) =
            (words::count(&m, &w, Mark::Filler), words::count(&m, &w, Mark::Repeat), words::count(&m, &w, Mark::Hedge));
        let said = (w.len() >= 20)
            .then(|| score::Said { wpm, slips_per_100: 100.0 * (fillers + repeats) as f32 / w.len() as f32 });
        let parts = score::parts(&v, wpm, said.as_ref());

        let o = &mut self.out;
        o.clear();
        let _ = write!(
            o,
            "{{\"duration\":{:.2},\"speaking\":{:.2},\"wpm\":{:.0},\"wpmFrom\":\"{}\",\"syllables\":{},\"hz\":{:.0},\"melody\":{:.2},\"loudness\":{:.1},\"words\":{},\"fillers\":{},\"repeats\":{},\"hedges\":{}",
            v.duration, v.speaking, wpm, if w.is_empty() { "sound" } else { "words" }, v.syllables.len(), v.median_hz, v.melody, v.loud_db, w.len(), fillers, repeats, hedges
        );
        let _ = match score::total(&parts) {
            Some(t) => write!(o, ",\"score\":{t:.0}"),
            None => write!(o, ",\"score\":null"),
        };
        o.push_str(",\"parts\":[");
        for (i, p) in parts.iter().enumerate() {
            let _ = write!(o, "{}{{\"name\":\"{}\",\"score\":{:.0},\"weight\":{:.2}}}", comma(i), p.name, p.score, p.weight);
        }
        o.push(']');
        spans(o, "pauses", &v.pauses);
        spans(o, "flat", &v.flat);
        spans(o, "faded", &v.faded);
        o.push_str(",\"marks\":[");
        for (i, (k, m)) in m.iter().enumerate() {
            let kind = match m {
                Mark::Filler => "filler",
                Mark::Repeat => "repeat",
                Mark::Hedge => "hedge",
            };
            let _ = write!(o, "{}[{k},\"{kind}\"]", comma(i));
        }
        // Pace in 10 second steps, to show where it runs away.
        o.push_str("],\"pace\":[");
        let times: Vec<f32> = if w.is_empty() { v.syllables.clone() } else { w.iter().map(|x| x.at.from).collect() };
        let per = if w.is_empty() { SYLLABLES_PER_WORD } else { 1.0 };
        let mut t = 0.0;
        let mut i = 0;
        while t + 5.0 <= v.duration {
            let end = (t + 10.0).min(v.duration);
            let c = times.iter().filter(|x| **x >= t && **x < end).count() as f32 / per;
            let _ = write!(o, "{}{:.0}", comma(i), 60.0 * c / (end - t));
            t += 10.0;
            i += 1;
        }
        // The drawn line: 20 points a second, [loudness, semitones or null].
        o.push_str("],\"line\":[");
        if let Some(level) = voice::speech_level(&self.frames) {
            let pitch = voice::clean_pitch(&self.frames, level);
            for (i, c) in (0..self.frames.len()).step_by(5).enumerate() {
                let r = c..(c + 5).min(self.frames.len());
                let db = self.frames[r.clone()].iter().map(|f| f.db).fold(-90.0, f32::max);
                let h: Vec<f32> = pitch[r].iter().copied().filter(|h| *h > 0.0).collect();
                let _ = write!(o, "{}[{:.0},", comma(i), db);
                if h.is_empty() || db <= level {
                    o.push_str("null]");
                } else {
                    let _ = write!(o, "{:.1}]", voice::semitones(h.iter().sum::<f32>() / h.len() as f32, v.median_hz));
                }
            }
        }
        o.push_str("]}");
        &self.out
    }
}

fn voice_level(frames: &[Frame], level: f32) -> f32 {
    let mut v: Vec<f32> = frames.iter().filter(|f| f.db > level).map(|f| f.db).collect();
    v.sort_by(|a, b| a.total_cmp(b));
    voice::percentile(&v, 0.5)
}

fn comma(i: usize) -> &'static str {
    if i == 0 { "" } else { "," }
}

fn spans(o: &mut String, name: &str, s: &[Span]) {
    let _ = write!(o, ",\"{name}\":[");
    for (i, p) in s.iter().enumerate() {
        let _ = write!(o, "{}[{:.2},{:.2}]", comma(i), p.from, p.to);
    }
    o.push(']');
}

// The interface both platforms call. Pointers come from `pc_alloc` or `pc_new`.

/// Numbers written by `pc_live`.
pub const LIVE_FIELDS: usize = 9;

#[no_mangle]
pub extern "C" fn pc_new(input_rate: f32) -> *mut Engine {
    Box::into_raw(Box::new(Engine::new(input_rate)))
}

/// # Safety
/// `e` must come from `pc_new` and not be used again.
#[no_mangle]
pub unsafe extern "C" fn pc_drop(e: *mut Engine) {
    if !e.is_null() {
        drop(Box::from_raw(e));
    }
}

/// Room for `len` bytes, aligned for f32.
#[no_mangle]
pub extern "C" fn pc_alloc(len: usize) -> *mut u8 {
    Box::into_raw(vec![0u32; len.div_ceil(4)].into_boxed_slice()) as *mut u8
}

/// # Safety
/// `p` must come from `pc_alloc(len)` with the same `len`.
#[no_mangle]
pub unsafe extern "C" fn pc_free(p: *mut u8, len: usize) {
    drop(Box::from_raw(std::ptr::slice_from_raw_parts_mut(p as *mut u32, len.div_ceil(4))));
}

/// # Safety
/// `samples` must point at `n` readable f32 values.
#[no_mangle]
pub unsafe extern "C" fn pc_push(e: *mut Engine, samples: *const f32, n: usize) {
    (*e).push(std::slice::from_raw_parts(samples, n));
}

/// Writes time, dB, Hz, speaking, silence, wpm, melody, cue, run.
/// # Safety
/// `out` must have room for `LIVE_FIELDS` f32 values.
#[no_mangle]
pub unsafe extern "C" fn pc_live(e: *const Engine, out: *mut f32) {
    let l = (*e).live();
    let v = [l.time, l.db, l.hz, l.speaking as u8 as f32, l.silence, l.wpm, l.melody, l.cue as f32, l.run];
    std::ptr::copy_nonoverlapping(v.as_ptr(), out, LIVE_FIELDS);
}

/// Builds the report and returns its length in bytes. Read it from `pc_text`.
/// # Safety
/// `transcript` must point at `n` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn pc_report(e: *mut Engine, transcript: *const u8, n: usize) -> usize {
    let text = if n == 0 { &[][..] } else { std::slice::from_raw_parts(transcript, n) };
    (*e).report(&String::from_utf8_lossy(text)).len()
}

/// # Safety
/// `e` must come from `pc_new`. The text is valid until the next call on `e`.
#[no_mangle]
pub unsafe extern "C" fn pc_text(e: *const Engine) -> *const u8 {
    (*e).out.as_ptr()
}
