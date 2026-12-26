//! Known sounds in, known answers out.
use pitch_engine::words::{count, marks, parse, Mark};
use pitch_engine::{score, Engine};

fn tone(hz: f32, secs: f32, rate: f32) -> Vec<f32> {
    (0..(secs * rate) as usize)
        .map(|i| {
            let t = i as f32 / rate;
            (1..8).map(|k| (std::f32::consts::TAU * hz * k as f32 * t).sin() / k as f32).sum::<f32>() * 0.1
        })
        .collect()
}
fn quiet(secs: f32, rate: f32) -> Vec<f32> {
    vec![0.0; (secs * rate) as usize]
}
fn field(json: &str, name: &str) -> f32 {
    let at = json.find(&format!("\"{name}\":")).unwrap() + name.len() + 3;
    json[at..].split([',', '}']).next().unwrap().parse().unwrap()
}
fn run(audio: &[f32], rate: f32, words: &str) -> String {
    let mut e = Engine::new(rate);
    audio.chunks(128).for_each(|c| e.push(c));
    e.report(words).to_string()
}

#[test]
fn hears_the_right_pitch_at_every_microphone_rate() {
    for rate in [16_000.0, 22_050.0, 44_100.0, 48_000.0, 96_000.0] {
        for hz in [80.0, 120.0, 210.0, 380.0] {
            let got = field(&run(&tone(hz, 2.0, rate), rate, ""), "hz");
            assert!((got - hz).abs() <= hz * 0.01 + 1.0, "{hz} Hz at {rate}: got {got}");
        }
    }
}

#[test]
fn measures_a_pause() {
    let audio = [quiet(0.5, 48e3), tone(150.0, 2.0, 48e3), quiet(1.3, 48e3), tone(150.0, 2.0, 48e3), quiet(0.5, 48e3)].concat();
    let json = run(&audio, 48e3, "");
    let p: Vec<f32> = json.split("\"pauses\":[[").nth(1).unwrap().split("]]").next().unwrap().split(',').map(|v| v.parse().unwrap()).collect();
    assert_eq!(p.len(), 2);
    assert!((p[1] - p[0] - 1.3).abs() < 0.06, "{p:?}");
}

#[test]
fn silence_and_noise_are_not_speech() {
    let mut seed = 1u32;
    let noise: Vec<f32> = (0..240_000)
        .map(|_| {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (seed >> 8) as f32 / 8_388_608.0 - 1.0
        })
        .map(|v| v * 0.1)
        .collect();
    for audio in [quiet(5.0, 48e3), noise, vec![]] {
        let json = run(&audio, 48e3, "");
        assert_eq!(field(&json, "speaking"), 0.0);
        assert!(json.contains("\"score\":null"));
    }
}

#[test]
fn chunk_size_does_not_change_the_answer() {
    let audio = [tone(140.0, 3.0, 44_100.0), quiet(0.8, 44_100.0), tone(180.0, 3.0, 44_100.0)].concat();
    let mut reports = [1usize, 128, 4096, usize::MAX].map(|n| {
        let mut e = Engine::new(44_100.0);
        audio.chunks(n.min(audio.len())).for_each(|c| e.push(c));
        e.report("").to_string()
    });
    reports.sort();
    assert_eq!(reports[0], reports[3]);
}

#[test]
fn a_flat_voice_is_caught() {
    let json = run(&tone(130.0, 14.0, 16e3), 16e3, "");
    assert!(field(&json, "melody") < 0.3);
    assert!(json.contains("\"flat\":[[0.00,"));
}

#[test]
fn short_clips_get_no_score() {
    assert!(run(&tone(130.0, 6.0, 16e3), 16e3, "").contains("\"score\":null"));
}

fn said(s: &str) -> Vec<pitch_engine::words::Word> {
    let lines: Vec<String> = s.split(' ').enumerate().map(|(i, w)| format!("{}\t{}\t{w}", i as f32 * 0.4, i as f32 * 0.4 + 0.38)).collect();
    parse(&lines.join("\n"))
}
fn slips(s: &str) -> (usize, usize, usize) {
    let w = said(s);
    let m = marks(&w);
    (count(&m, &w, Mark::Filler), count(&m, &w, Mark::Repeat), count(&m, &w, Mark::Hedge))
}

#[test]
fn fillers_depend_on_context() {
    assert_eq!(slips("It looks like a real product and I would like to show you."), (0, 0, 0));
    assert_eq!(slips("It is, like, um, a real product."), (2, 0, 0));
    assert_eq!(slips("You know the answer."), (0, 0, 0));
    assert_eq!(slips("We, you know, ship fast."), (1, 0, 0));
    assert_eq!(slips("We we ship the the product."), (0, 2, 0));
    assert_eq!(slips("The right time is right now."), (0, 0, 0));
    assert_eq!(slips("Maybe it kind of works."), (0, 0, 2));
    assert_eq!(slips("This kind of tool helps."), (0, 0, 0));
}

#[test]
fn broken_transcripts_are_survived() {
    assert_eq!(parse("nonsense\n1\t2\n\t\t\n5\t1\tbackwards\nNaN\t2\tx\n0.1\t0.2\tfine").len(), 1);
}

#[test]
fn score_falls_outside_the_band_and_never_leaves_0_to_100() {
    assert_eq!(score::band(140.0, 70.0, 120.0, 165.0, 230.0), 100.0);
    assert!(score::band(200.0, 70.0, 120.0, 165.0, 230.0) < 60.0);
    assert_eq!(score::band(999.0, 70.0, 120.0, 165.0, 230.0), 0.0);
    assert_eq!(score::band(0.0, 70.0, 120.0, 165.0, 230.0), 0.0);
}
