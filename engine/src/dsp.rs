//! Signal processing: resampling to 16 kHz, loudness, and pitch by the YIN method.

pub const RATE: f32 = 16_000.0;
/// One frame every 10 ms.
pub const HOP: usize = 160;
/// Loudness is measured over 25 ms.
const LOUD: usize = 400;
/// Pitch search range in Hz. Covers low male to high female speaking voices.
const F_MIN: f32 = 65.0;
const F_MAX: f32 = 420.0;
/// YIN compares this many samples (32 ms) at each lag.
const YIN_WIN: usize = 512;
const CLEAR: f32 = 0.15;
const ROUGH: f32 = 0.38;

/// Streaming windowed-sinc resampler from any input rate to 16 kHz.
pub struct Resampler {
    step: f64,
    pos: f64,
    half: usize,
    table: Vec<f32>,
    buf: Vec<f32>,
}

const PHASES: usize = 256;

impl Resampler {
    pub fn new(input_rate: f32) -> Self {
        let step = (input_rate / RATE) as f64;
        // Cut off below the lower of the two Nyquist limits so nothing folds back.
        let cutoff = 0.92 / step.max(1.0);
        let half = (12.0 * step.max(1.0)).ceil() as usize;
        let taps = 2 * half;
        let mut table = vec![0.0; (PHASES + 1) * taps];
        for p in 0..=PHASES {
            let frac = p as f64 / PHASES as f64;
            let row = &mut table[p * taps..(p + 1) * taps];
            let mut sum = 0.0;
            for (i, v) in row.iter_mut().enumerate() {
                let x = i as f64 - (half as f64 - 1.0) - frac;
                let s = if x.abs() < 1e-9 {
                    cutoff
                } else {
                    (std::f64::consts::PI * cutoff * x).sin() / (std::f64::consts::PI * x)
                };
                let w = 0.5 + 0.5 * (std::f64::consts::PI * x / (half as f64 + 1.0)).cos();
                *v = (s * w) as f32;
                sum += s * w;
            }
            row.iter_mut().for_each(|v| *v /= sum as f32);
        }
        Self { step, pos: 0.0, half, table, buf: vec![0.0; half - 1] }
    }

    pub fn push(&mut self, input: &[f32], out: &mut Vec<f32>) {
        self.buf.extend_from_slice(input);
        let taps = 2 * self.half;
        loop {
            let i = self.pos as usize;
            if i + taps > self.buf.len() {
                break;
            }
            let phase = ((self.pos - i as f64) * PHASES as f64).round() as usize;
            let row = &self.table[phase * taps..(phase + 1) * taps];
            out.push(self.buf[i..i + taps].iter().zip(row).map(|(a, b)| a * b).sum());
            self.pos += self.step;
        }
        let used = (self.pos as usize).min(self.buf.len());
        self.buf.drain(..used);
        self.pos -= used as f64;
    }
}

/// What we know about one 10 ms slice of sound.
#[derive(Clone, Copy, Default, Debug)]
pub struct Frame {
    /// Loudness in dB below full scale.
    pub db: f32,
    /// Pitch in Hz, or 0 when the sound has no clear pitch.
    pub hz: f32,
    /// Loudness of the 300 to 2500 Hz band, where vowels carry their energy.
    pub vowel: f32,
}

/// A second-order filter (Audio EQ Cookbook).
struct Biquad {
    b: [f32; 3],
    a: [f32; 2],
    z: [f32; 2],
}

impl Biquad {
    fn new(hz: f32, high_pass: bool) -> Self {
        let w = std::f32::consts::TAU * hz / RATE;
        let (sin, cos) = w.sin_cos();
        let alpha = sin / std::f32::consts::SQRT_2;
        let a0 = 1.0 + alpha;
        let k = if high_pass { (1.0 + cos) / 2.0 } else { (1.0 - cos) / 2.0 };
        let mid = if high_pass { -2.0 * k } else { 2.0 * k };
        Self { b: [k / a0, mid / a0, k / a0], a: [-2.0 * cos / a0, (1.0 - alpha) / a0], z: [0.0; 2] }
    }
    fn run(&mut self, x: f32) -> f32 {
        let y = self.b[0] * x + self.z[0];
        self.z[0] = self.b[1] * x - self.a[0] * y + self.z[1];
        self.z[1] = self.b[2] * x - self.a[1] * y;
        y
    }
}

/// Turns a stream of samples into frames.
pub struct Analyser {
    resampler: Resampler,
    buf: Vec<f32>,
    band: Vec<f32>,
    diff: Vec<f32>,
    dc: f32,
    high: Biquad,
    low: Biquad,
}

impl Analyser {
    pub fn new(input_rate: f32) -> Self {
        Self {
            resampler: Resampler::new(input_rate),
            buf: Vec::new(),
            diff: vec![0.0; (RATE / F_MIN) as usize + 2],
            dc: 0.0,
            band: Vec::new(),
            high: Biquad::new(300.0, true),
            low: Biquad::new(2500.0, false),
        }
    }

    pub fn push(&mut self, input: &[f32], frames: &mut Vec<Frame>) {
        let from = self.buf.len();
        self.resampler.push(input, &mut self.buf);
        // Remove any constant offset a cheap microphone adds.
        for v in &mut self.buf[from..] {
            self.dc += 0.0008 * (*v - self.dc);
            *v -= self.dc;
            self.band.push(self.low.run(self.high.run(*v)));
        }
        let need = YIN_WIN + self.diff.len();
        let mut at = 0;
        while at + need <= self.buf.len() {
            let win = &self.buf[at..at + need];
            let centre = need / 2;
            let loud = &win[centre - LOUD / 2..centre + LOUD / 2];
            let rms = (loud.iter().map(|v| v * v).sum::<f32>() / LOUD as f32).sqrt();
            let db = 20.0 * rms.max(1e-5).log10();
            let hz = if db > -62.0 { yin(win, &mut self.diff) } else { 0.0 };
            // A shorter, bell-shaped window keeps neighbouring syllables apart.
            let near = &self.band[at + centre - 160..at + centre + 160];
            let e: f32 = near.iter().enumerate().map(|(i, v)| v * v * (1.0 - ((i as f32 - 159.5) / 160.0).powi(2))).sum::<f32>() / 213.0;
            frames.push(Frame { db, hz, vowel: 10.0 * e.max(1e-10).log10() });
            at += HOP;
        }
        self.buf.drain(..at);
        self.band.drain(..at);
    }
}

/// YIN (de Cheveigne and Kawahara, 2002): find the lag at which the wave best repeats itself.
fn yin(x: &[f32], d: &mut [f32]) -> f32 {
    let max_lag = d.len() - 1;
    let min_lag = (RATE / F_MAX) as usize;
    d[0] = 1.0;
    let mut running = 0.0;
    for lag in 1..=max_lag {
        let mut sum = 0.0;
        for (a, b) in x[..YIN_WIN].iter().zip(&x[lag..lag + YIN_WIN]) {
            let e = a - b;
            sum += e * e;
        }
        running += sum;
        d[lag] = if running > 0.0 { sum * lag as f32 / running } else { 1.0 };
    }
    // Take the first clear dip. If none is that clear, take the best one, as long as the sound
    // still repeats itself reasonably well. Breathy and creaky voices need this.
    let mut lag = (min_lag..max_lag).find(|l| d[*l] < CLEAR).unwrap_or_else(|| {
        (min_lag..max_lag).min_by(|a, b| d[*a].total_cmp(&d[*b])).unwrap_or(min_lag)
    });
    while lag + 1 < max_lag && d[lag + 1] < d[lag] {
        lag += 1;
    }
    if d[lag] > ROUGH || lag <= min_lag {
        return 0.0;
    }
    // Fit a parabola through the dip for a finer answer than whole samples.
    let (a, b, c) = (d[lag - 1], d[lag], d[lag + 1]);
    let den = a - 2.0 * b + c;
    let shift = if den.abs() > 1e-9 { 0.5 * (a - c) / den } else { 0.0 };
    RATE / (lag as f32 + shift.clamp(-0.5, 0.5))
}
