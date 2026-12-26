//! Reads raw 32-bit float mono audio from stdin and prints the report.
//! cargo run --release --example measure -- 48000 [words.tsv] < audio.f32
use std::io::Read;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let rate: f32 = args.get(1).and_then(|r| r.parse().ok()).unwrap_or(16_000.0);
    let words = args.get(2).map(|p| std::fs::read_to_string(p).expect("words file")).unwrap_or_default();
    let mut raw = Vec::new();
    std::io::stdin().read_to_end(&mut raw).expect("audio");
    let audio: Vec<f32> = raw.chunks_exact(4).map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]])).collect();
    let mut e = pitch_engine::Engine::new(rate);
    let start = std::time::Instant::now();
    audio.chunks(128).for_each(|c| e.push(c));
    let took = start.elapsed().as_secs_f32();
    println!("{}", e.report(&words));
    eprintln!("{:.0}x faster than real time", audio.len() as f32 / rate / took);
}
