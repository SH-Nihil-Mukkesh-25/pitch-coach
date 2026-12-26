# Pitch Coach

**Practise out loud for interviews, presentations and pitches. See how you sound.**

Pitch Coach draws your voice as you speak. The line rises with your pitch, thickens as you get louder and breaks when you pause.

**[Try it in your browser](https://pitch-coach-shnm.vercel.app)** or [get the Android app](https://github.com/SH-Nihil-Mukkesh-25/pitch-coach/releases/latest). No login. You can start without an AI key.

![Speak with an interview question, a labelled Kennedy voice sample and a two-minute time limit](docs/home.png)

[Your first take](#your-first-take) · [Interview prep](#interview-prep-from-your-resume) · [How it works](#how-it-works) · [Privacy](#your-key-and-your-voice) · [Run locally](#run-it)

## Your first take

<table>
<tr>
<td width="32%" valign="top">
<img src="docs/phone.png" alt="Dark mode during a practice answer, showing the question, timer, live voice line, pace, melody and pauses">
</td>
<td valign="middle">

**Pick a question.** Open Speak and choose an interview, presentation or pitch. Try the suggested question or select **Type my own**.

**Answer out loud.** Choose a time limit and start the microphone. Watch the line for a stretch where you went flat, rushed or let a sentence fade. **That part uses no AI at all.**

**Listen back.** Select **I’m done** to see the report. Tap the line to hear that moment. Try one change and select **Go again**.

**Compare takes.** History keeps past results on your device. Recordings are never stored.

</td>
</tr>
</table>

![Delivery score with pace, melody, pauses, endings, word choice and a voice line for playback](docs/report.png)

<sub>Screens are from the website's automated test, which speaks with a computer voice and uses sample AI replies. The resume, job and presentation are fictional.</sub>

## What are you getting ready for?

| You have | What you do here |
| --- | --- |
| **An interview** for a placement, internship or job | Add your resume and the job. Get the questions they would really ask you, practise each one, then sit a full interview of 5, 10 or 15 minutes |
| **A presentation** for a class, seminar or project review | Open your slides as a PDF. Each one gets a fix, words to say and its share of the time. Rehearse against the clock, then take a professor’s questions |
| **A pitch** for a hackathon, startup or idea | Talk for up to five minutes, or face an investor or a hackathon judge who cuts in when you get vague |

## Interview prep from your resume

![Questions made from a resume, what counts in your favour, and where they will push](docs/prep.png)

1. **Add your resume** as a PDF, a Word file or pasted text, and the job post if you have one.
2. **Pick the interview.** HR round, behavioural, technical, your projects, system design, case and estimates, group discussion, viva, admission or scholarship, or a salary talk. Each has its own interviewer, questions and idea of a good answer.
3. **See what is coming.** You get what counts in your favour, where they will push, an honest way to handle it, and eight questions. A question only says “from your resume” when those words are really in it.
4. **Practise one at a time.** You see whether you answered it, which part was missing, and a stronger answer built from your own facts. Facts you did not give are left as [blanks] to fill in. **Fill the [brackets] yourself.**
5. **Sit the whole interview.** The interviewer has read your resume and the job, asks out loud, and follows up on what you say.

Without a key you still get the built-in questions for all ten kinds, and your voice is measured.

## Q&A

The interviewer asks a question out loud. Answer it in your own words. When you pause, the interviewer can follow up on a detail you mentioned. The conversation stays below the live voice line.

| During the interview | After the interview |
| --- | --- |
| ![A follow-up about student interviews, with the exchange below the voice line](docs/judge.png) | ![The verdict, remaining doubts and a stronger answer to each question](docs/verdict.png) |

## Rehearse a presentation

Open a PDF in **Slides**, choose your audience and set the time available. You can rehearse without a key. With your own AI key, you can also review each slide and take questions on the deck.

![Two slides from a student project, with a suggested fix, speaking notes and time for each](docs/slides.png)

## How it works

![Architecture](docs/architecture.png)

### Why it is built this way

Someone practising the night before needs to go again quickly, without anyone hearing the bad takes. Each choice comes from that. The interviews live in [one list](web/src/interviews.json) that both the website and the app use, so adding a new kind is a few lines.

| What you need | What we did | On the website | On the phone |
| --- | --- | --- | --- |
| A score as soon as you stop | The engine measures while you talk, so there is no upload to wait for | It runs on the browser’s audio thread, so it stays smooth while the AI thinks | It runs as native code, and works with no internet |
| Bad takes stay private | No server and no account. Sound leaves only if you add your own key | Your key is forgotten when you close the tab, unless you ask it to stay | Your key is kept in Android’s encrypted storage |
| Practice anywhere | The website and the app share one engine, so both measure you the same way | Nothing to install, so a college lab computer works | Fits a last run in the corridor. The screen stays on while you talk |
| It should feel real | Questions are spoken out loud, at a natural gap | There is room for slides, notes and the full written version | The question stays on screen while you answer |

### How a take becomes a score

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
- Phone numbers, emails and links are taken out of your resume before its text goes to the AI. On the website the file itself is read in your browser, unless it is a scan. In the app, Android cannot read the text in a PDF, so your AI account reads its pages as pictures, once.
- On the website your resume is forgotten when you close the tab, unless you ask it to stay. In the app it stays in the app’s own folder until you clear it.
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

## Project map

| Folder | What is in it |
| --- | --- |
| `engine/` | The Rust engine. `dsp.rs` finds pitch and loudness, `voice.rs` finds pauses, pace and melody, `words.rs` finds fillers, `score.rs` is the whole scoring rule |
| `web/` | The website, in React and TypeScript |
| `app/` | The Android app, in Flutter |
| `docs/` | Pictures for this page |

## Credits and licence

Version 1 was a team project: a Flutter app with a FastAPI server, by [Dakshin10](https://github.com/Dakshin10), [SH-Nihil-Mukkesh-25](https://github.com/SH-Nihil-Mukkesh-25), Dante sos, themadmind and MMADHANCSE. It is still here under the [`v1`](https://github.com/SH-Nihil-Mukkesh-25/pitch-coach/tree/v1) tag.

Version 2 is a rebuild around one shared engine, with no server and no accounts. It keeps ideas from version 1, including fillers judged in context and slide review for different audiences.

The font is [Schibsted Grotesk](https://github.com/schibsted/schibsted-grotesk), under the SIL Open Font License.
