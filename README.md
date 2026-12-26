# Pitch Coach

Say your pitch out loud and see what people hear. Then face a judge who interrupts you.

**[Try it in your browser](https://pitch-coach-shnm.vercel.app)** or [get the Android app](https://github.com/SH-Nihil-Mukkesh-25/pitch-coach/releases/latest). No login. You can start without an AI key.

![The start page: say it out loud, see what they hear](docs/home.png)

## What it does

**Speak.** Talk for up to five minutes. Your voice is drawn as one line: height is pitch, thickness is loudness, gaps are pauses. You see where you rushed, went flat, or let a sentence fade. This part uses no AI at all.

**Judge.** Pick an investor, a hackathon judge, an interviewer or a professor. When you get vague or dodge a question, they cut in out loud and you answer on the spot. At the end you hear where they stand, and get a stronger version of each answer.

**Slides.** Open a PDF. Every slide gets one fix, words to say, and its share of the time. Then you rehearse against the clock.

| Your result | The judge cuts in |
| --- | --- |
| ![A score, the voice line, and notes with quotes](docs/report.png) | ![A live pitch with an interruption](docs/judge.png) |
| **The verdict** | **Slide review** |
| ![What worked, what is in doubt, and stronger answers](docs/verdict.png) | ![One fix, a line to say and a time for each slide](docs/slides.png) |

On a phone, in dark mode:

![Four phone screens](docs/phone.png)

<sub>Screens are from the website's automated test, which speaks with a computer voice and uses sample AI replies.</sub>

## How it works

![Architecture](docs/architecture.png)

**One engine, two platforms.** All the listening is done by a small Rust library with no dependencies. The website runs it as WebAssembly on the browser's audio thread. The Flutter app calls the same code through `dart:ffi`. In a test with the same 34 second recording, all 20 measurements and all 686 points on the voice line came out identical on both.

**The AI never measures anything.** It only reads what was said. Numbers come from the engine, and the score is made of five measured parts with no fixed bonuses. If there is too little speech to judge, you get no score instead of a guess.

**The AI gets checked.** Speech models sometimes invent words during silence, so words the engine heard as silence are dropped. A coaching note is only shown if its quote can be found in what you really said.

**Knowing when to interrupt.** The engine spots a natural gap, the way a polite person would. Only then is the AI asked whether what was just said deserves a question. It does not get to talk over you.

### How accurate is it?

Compared with [Praat](https://www.praat.org), the tool speech scientists use. Run it yourself with [`engine/bench/praat.py`](engine/bench/praat.py).

| Recording | Middle pitch, ours | Praat | Movement in semitones, ours | Praat |
| --- | --- | --- | --- | --- |
| Human, 11 seconds | 247 Hz | 237 Hz | 2.63 | 2.69 |
| Human, 30 seconds | 109 Hz | 108 Hz | 2.30 | 2.68 |
| Human, 60 seconds | 188 Hz | 188 Hz | 3.08 | 3.05 |

Speaking pace, estimated from sound alone, was within about 10% on nine computer-voice clips from 110 to 215 words a minute. With a key, pace is counted from the real words instead. The engine runs over 100 times faster than real time.

It is tuned for English, and it has not been tested on a wide range of people or accents yet.

## Your key and your voice

- Your key goes from your device straight to Groq or OpenAI. There is no Pitch Coach server.
- On the website, the key is forgotten when you close the tab unless you ask it to stay. In the app, it is kept in Android's encrypted storage.
- The website's [security rules](web/vercel.json) make the browser block any connection except to those two companies, so this is enforced and not only promised.
- Recordings are never stored. Past results stay on your device.

## Run it

**Website** (Node 22 or newer)

```sh
cd web
npm install
npm run dev
```

**Engine** (Rust)

```sh
cd engine
cargo test --release
rustup target add wasm32-unknown-unknown
cargo build --release --target wasm32-unknown-unknown
cp target/wasm32-unknown-unknown/release/pitch_engine.wasm ../web/public/
```

**Build the app** (Flutter 3.38, Rust and the Android NDK)

```sh
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
cargo install cargo-ndk
cd engine
cargo ndk -t arm64-v8a -t armeabi-v7a -t x86_64 -o ../app/android/app/src/main/jniLibs build --release
cd ../app
flutter run
```

You do not need any of that to get an APK. Every push to `main` builds one and puts it on the [releases page](https://github.com/SH-Nihil-Mukkesh-25/pitch-coach/releases/latest).

## What is where

| Folder | What is in it |
| --- | --- |
| `engine/` | The Rust engine. `dsp.rs` finds pitch and loudness, `voice.rs` finds pauses, pace and melody, `words.rs` finds fillers, `score.rs` is the whole scoring rule |
| `web/` | The website, in React and TypeScript |
| `app/` | The Android app, in Flutter |
| `docs/` | Pictures for this page |

## Who made it

Version 1 was a team project: a Flutter app with a FastAPI server, by [Dakshin10](https://github.com/Dakshin10), [SH-Nihil-Mukkesh-25](https://github.com/SH-Nihil-Mukkesh-25), Dante sos, themadmind and MMADHANCSE. It is still here under the [`v1`](https://github.com/SH-Nihil-Mukkesh-25/pitch-coach/tree/v1) tag.

Version 2 is a rebuild around one shared engine, with no server and no accounts. It keeps ideas from version 1, including fillers judged in context and slide review for different audiences.

The font is [Schibsted Grotesk](https://github.com/schibsted/schibsted-grotesk), under the SIL Open Font License.
