//! The score. Every number here comes from something measured; there are no fixed bonuses.
//! Each part is worth 0 to 100. A part with nothing to judge it on is left out, never guessed.

use crate::voice::Voice;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Part {
    pub name: &'static str,
    pub score: f32,
    pub weight: f32,
}

/// Less speech than this says nothing reliable.
pub const MIN_SPEAKING_S: f32 = 12.0;

/// Full marks between `lo` and `hi`, falling in a straight line to zero at the outer limits.
pub fn band(x: f32, zero_lo: f32, lo: f32, hi: f32, zero_hi: f32) -> f32 {
    let s = if x < lo {
        (x - zero_lo) / (lo - zero_lo)
    } else if x > hi {
        (zero_hi - x) / (zero_hi - hi)
    } else {
        1.0
    };
    100.0 * s.clamp(0.0, 1.0)
}

pub struct Said {
    pub wpm: f32,
    pub slips_per_100: f32,
}

pub fn parts(v: &Voice, wpm: f32, said: Option<&Said>) -> Vec<Part> {
    if v.speaking < MIN_SPEAKING_S {
        return Vec::new();
    }
    let mut p = vec![
        Part { name: "pace", score: band(wpm, 70.0, 120.0, 165.0, 230.0), weight: 0.25 },
        Part { name: "melody", score: band(v.melody, 0.6, 2.4, 5.5, 9.0), weight: 0.25 },
    ];
    if v.duration > 20.0 {
        // Share of time spent silent between phrases. Too little rushes people, too much loses them.
        let quiet = v.pauses.iter().map(|s| s.len()).sum::<f32>() / (v.speaking + v.pauses.iter().map(|s| s.len()).sum::<f32>());
        let dead = v.pauses.iter().filter(|s| s.len() > 3.0).count() as f32;
        p.push(Part { name: "pauses", score: (band(quiet, 0.0, 0.10, 0.28, 0.55) - 12.0 * dead).max(0.0), weight: 0.2 });
    }
    let long = v.phrases.iter().filter(|s| s.len() > 1.2).count();
    if long >= 3 {
        p.push(Part { name: "endings", score: 100.0 * (1.0 - v.faded.len() as f32 / long as f32), weight: 0.1 });
    }
    if let Some(s) = said {
        p.push(Part { name: "clean", score: band(s.slips_per_100, -1.0, 0.0, 1.0, 11.0), weight: 0.2 });
    }
    p
}

pub fn total(p: &[Part]) -> Option<f32> {
    let w: f32 = p.iter().map(|x| x.weight).sum();
    (w > 0.0).then(|| p.iter().map(|x| x.score * x.weight).sum::<f32>() / w)
}
