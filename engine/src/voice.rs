//! Speaking behaviour from frames: speech and pauses, syllables, melody, phrase endings.

use crate::dsp::Frame;

pub const FPS: f32 = 100.0;
/// Average syllables per word in spoken English. Only used before a transcript exists.
pub const SYLLABLES_PER_WORD: f32 = 1.4;
/// How far the vowel band must dip between two syllables.
const DIP_DB: f32 = 1.0;
/// A gap this long counts as a pause a listener notices.
pub const PAUSE_S: f32 = 0.35;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Span {
    pub from: f32,
    pub to: f32,
}
impl Span {
    pub fn len(&self) -> f32 {
        self.to - self.from
    }
}

#[derive(Default, Debug, Clone)]
pub struct Voice {
    pub duration: f32,
    pub phrases: Vec<Span>,
    pub pauses: Vec<Span>,
    pub speaking: f32,
    pub syllables: Vec<f32>,
    pub median_hz: f32,
    /// How far the pitch moves, in semitones (standard deviation).
    pub melody: f32,
    /// Stretches of at least 8 seconds where the pitch barely moves.
    pub flat: Vec<Span>,
    /// Phrases whose last words sink well below the rest.
    pub faded: Vec<Span>,
    pub loud_db: f32,
}

pub fn percentile(sorted: &[f32], p: f32) -> f32 {
    if sorted.is_empty() {
        return 0.0;
    }
    sorted[((sorted.len() - 1) as f32 * p).round() as usize]
}

fn sorted(mut v: Vec<f32>) -> Vec<f32> {
    v.sort_by(|a, b| a.total_cmp(b));
    v
}

pub fn semitones(hz: f32, base: f32) -> f32 {
    12.0 * (hz / base).log2()
}

pub fn spread(v: &[f32]) -> f32 {
    if v.len() < 2 {
        return 0.0;
    }
    let m = v.iter().sum::<f32>() / v.len() as f32;
    (v.iter().map(|x| (x - m) * (x - m)).sum::<f32>() / v.len() as f32).sqrt()
}

/// The level that separates voice from room, judged from the recording itself.
/// Returns None when nothing stands out from the background.
pub fn speech_level(frames: &[Frame]) -> Option<f32> {
    let all = sorted(frames.iter().map(|f| f.db).collect());
    let (floor, top) = (percentile(&all, 0.05), percentile(&all, 0.97));
    if top < -52.0 || (top - floor < 8.0 && frames.iter().filter(|f| f.hz > 0.0).count() * 4 < frames.len()) {
        return None;
    }
    // Someone talking without a break leaves no quiet part to measure, so cap how high the line can go.
    Some((top - 26.0).max((floor + 7.0).min(top - 12.0)))
}

/// Pitch with stray octave jumps removed.
pub fn clean_pitch(frames: &[Frame], level: f32) -> Vec<f32> {
    let voiced = sorted(frames.iter().filter(|f| f.hz > 0.0 && f.db > level).map(|f| f.hz).collect());
    let mid = percentile(&voiced, 0.5);
    (0..frames.len())
        .map(|i| {
            let f = frames[i];
            if f.hz <= 0.0 || f.db <= level || semitones(f.hz, mid).abs() > 11.0 {
                return 0.0;
            }
            let near: Vec<f32> =
                frames[i.saturating_sub(2)..(i + 3).min(frames.len())].iter().map(|g| g.hz).filter(|h| *h > 0.0).collect();
            if near.len() < 3 {
                return 0.0;
            }
            percentile(&sorted(near), 0.5)
        })
        .collect()
}

fn phrases(frames: &[Frame], level: f32) -> Vec<Span> {
    let mut out: Vec<Span> = Vec::new();
    let mut start = None;
    for i in 0..=frames.len() {
        let on = i < frames.len() && frames[i].db > level;
        match (on, start) {
            (true, None) => start = Some(i),
            (false, Some(s)) => {
                let span = Span { from: s as f32 / FPS, to: i as f32 / FPS };
                match out.last_mut() {
                    Some(last) if span.from - last.to < PAUSE_S => last.to = span.to,
                    _ => out.push(span),
                }
                start = None;
            }
            _ => {}
        }
    }
    // Clicks, coughs and chair creaks are short and have no pitch.
    out.retain(|s| {
        let (a, b) = ((s.from * FPS) as usize, ((s.to * FPS) as usize).min(frames.len()));
        s.len() >= 0.12 && frames[a..b].iter().filter(|f| f.hz > 0.0).count() >= 5
    });
    out
}

/// Count syllables as peaks in the vowel band with a real dip between them
/// (after de Jong and Wempe, 2009, who used plain loudness).
pub fn syllables(frames: &[Frame], level: f32) -> Vec<f32> {
    let n = frames.len();
    let smooth: Vec<f32> = (0..n)
        .map(|i| {
            let w = &frames[i.saturating_sub(1)..(i + 2).min(n)];
            w.iter().map(|f| f.vowel).sum::<f32>() / w.len() as f32
        })
        .collect();
    let mut loud: Vec<f32> = frames.iter().zip(&smooth).filter(|(f, _)| f.db > level).map(|(_, v)| *v).collect();
    loud.sort_by(|a, b| a.total_cmp(b));
    let gate = percentile(&loud, 0.95) - 25.0;
    let mut peaks: Vec<usize> = Vec::new();
    let mut valley = f32::MAX;
    for i in 1..n.saturating_sub(1) {
        valley = valley.min(smooth[i]);
        if smooth[i] < smooth[i - 1] || smooth[i] <= smooth[i + 1] || smooth[i] < gate || frames[i].db < level {
            continue;
        }
        // Only voiced sounds make a syllable; this drops the hiss of "s" and "sh".
        let near = &frames[i.saturating_sub(3)..(i + 4).min(n)];
        if near.iter().filter(|f| f.hz > 0.0).count() < 3 {
            continue;
        }
        match peaks.last().copied() {
            Some(p) if smooth[p].min(smooth[i]) - valley < DIP_DB || i - p < 7 => {
                // Same syllable: keep the louder peak.
                if smooth[i] > smooth[p] {
                    *peaks.last_mut().unwrap() = i;
                    valley = smooth[i];
                }
            }
            _ => {
                peaks.push(i);
                valley = smooth[i];
            }
        }
    }
    peaks.into_iter().map(|i| i as f32 / FPS).collect()
}

pub fn analyse(frames: &[Frame]) -> Voice {
    let duration = frames.len() as f32 / FPS;
    let Some(level) = speech_level(frames) else {
        return Voice { duration, ..Default::default() };
    };
    let phrases = phrases(frames, level);
    let pauses: Vec<Span> = phrases.windows(2).map(|w| Span { from: w[0].to, to: w[1].from }).collect();
    let speaking = phrases.iter().map(Span::len).sum();
    let inside = |t: f32| phrases.iter().any(|p| t >= p.from && t <= p.to);
    let syllables = syllables(frames, level).into_iter().filter(|t| inside(*t)).collect();

    let pitch = clean_pitch(frames, level);
    let voiced = sorted(pitch.iter().copied().filter(|h| *h > 0.0).collect());
    let median_hz = percentile(&voiced, 0.5);
    let st: Vec<f32> = pitch.iter().map(|h| if *h > 0.0 { semitones(*h, median_hz) } else { f32::NAN }).collect();
    let real = |r: &[f32]| r.iter().copied().filter(|v| !v.is_nan()).collect::<Vec<_>>();

    // Slide an 8 second window along and join the parts where the melody goes flat.
    let mut flat: Vec<Span> = Vec::new();
    let win = (8.0 * FPS) as usize;
    let mut i = 0;
    while i + win <= st.len() {
        let v = real(&st[i..i + win]);
        if v.len() > 250 && spread(&v) < 1.3 {
            let s = Span { from: i as f32 / FPS, to: (i + win) as f32 / FPS };
            match flat.last_mut() {
                Some(l) if s.from <= l.to => l.to = s.to,
                _ => flat.push(s),
            }
        }
        i += 50;
    }

    // Compare the end of each phrase with its body. Everyone drops a little; a big drop loses the last word.
    let mean_db = |a: f32, b: f32| {
        let v: Vec<f32> = frames[(a * FPS) as usize..((b * FPS) as usize).min(frames.len())]
            .iter()
            .filter(|f| f.db > level && f.hz > 0.0)
            .map(|f| f.db)
            .collect();
        if v.len() < 8 { None } else { Some(v.iter().sum::<f32>() / v.len() as f32) }
    };
    let faded = phrases
        .iter()
        .filter(|p| p.len() > 1.2)
        .filter(|p| match (mean_db(p.from, p.to - 0.45), mean_db(p.to - 0.45, p.to)) {
            (Some(body), Some(end)) => body - end > 8.0,
            _ => false,
        })
        .copied()
        .collect();

    let loud: Vec<f32> = frames.iter().filter(|f| f.db > level && f.hz > 0.0).map(|f| f.db).collect();
    Voice {
        duration,
        pauses,
        speaking,
        syllables,
        median_hz,
        melody: spread(&real(&st)),
        flat,
        faded,
        loud_db: percentile(&sorted(loud), 0.5),
        phrases,
    }
}
