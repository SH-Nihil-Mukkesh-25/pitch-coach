//! What was said: fillers in context, repeats, and true words per minute.

use crate::voice::Span;

#[derive(Clone, Debug)]
pub struct Word {
    pub text: String,
    pub at: Span,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mark {
    Filler,
    Repeat,
    Hedge,
}

/// Lines of `start<TAB>end<TAB>word`. Anything that does not fit is skipped.
pub fn parse(text: &str) -> Vec<Word> {
    text.lines()
        .filter_map(|l| {
            let mut p = l.splitn(3, '\t');
            let from: f32 = p.next()?.trim().parse().ok()?;
            let to: f32 = p.next()?.trim().parse().ok()?;
            let text = p.next()?.trim().to_string();
            (!text.is_empty() && from.is_finite() && to >= from).then_some(Word { text, at: Span { from, to } })
        })
        .collect()
}

fn bare(w: &str) -> String {
    w.trim_matches(|c: char| !c.is_alphanumeric()).to_lowercase()
}

const ALWAYS: [&str; 8] = ["um", "uh", "umm", "uhh", "uhm", "er", "erm", "hmm"];
const SOMETIMES: [&str; 5] = ["basically", "actually", "literally", "right", "okay"];
const HEDGES: [&str; 6] = ["maybe", "hopefully", "probably", "somewhat", "possibly", "perhaps"];
/// After these, "like" is doing a real job: "looks like", "would like".
const LIKE_IS_REAL: [&str; 24] = [
    "i", "we", "you", "they", "would", "d", "i'd", "we'd", "looks", "look", "looked", "feels", "feel", "felt",
    "sounds", "seems", "something", "things", "anything", "nothing", "more", "much", "just", "people",
];

/// Marks each word that weakens the delivery. The same word can be fine or a filler, so
/// the words around it and the silence next to it decide.
pub fn marks(w: &[Word]) -> Vec<(usize, Mark)> {
    let b: Vec<String> = w.iter().map(|x| bare(&x.text)).collect();
    let mut out = Vec::new();
    let mut i = 0;
    while i < w.len() {
        let prev = if i > 0 { b[i - 1].as_str() } else { "" };
        let next = b.get(i + 1).map_or("", |s| s.as_str());
        let before = if i > 0 { w[i].at.from - w[i - 1].at.to } else { 1.0 };
        let after = if i + 1 < w.len() { w[i + 1].at.from - w[i].at.to } else { 1.0 };
        let comma = w[i].text.ends_with(',') || (i > 0 && w[i - 1].text.ends_with(','));
        let t = b[i].as_str();
        let starts = i == 0 || w[i - 1].text.ends_with(['.', '!', '?']);

        if !prev.is_empty() && t == prev && before < 0.8 && t.len() < 9 && !["had", "that", "very", "really"].contains(&t) {
            out.push((i, Mark::Repeat));
        } else if ALWAYS.contains(&t) {
            out.push((i, Mark::Filler));
        } else if t == "like" {
            let real = LIKE_IS_REAL.contains(&prev) || next == "to" || prev.ends_with("n't") || prev.is_empty();
            if (!real && (comma || before > 0.25 || after > 0.25 || ["is", "was", "were", "are", "and", "so", "it's"].contains(&prev)))
                || (real && before > 0.4 && after > 0.4)
            {
                out.push((i, Mark::Filler));
            }
        } else if SOMETIMES.contains(&t) {
            let busy = t == "right" && (prev == "the" || prev == "all" || ["now", "away", "here", "side"].contains(&next));
            if !busy && (comma || (before > 0.25 && after > 0.25) || ALWAYS.contains(&prev)) {
                out.push((i, Mark::Filler));
            }
        } else if t == "so" && (starts || comma) && (after > 0.3 || w[i].text.ends_with(',')) {
            out.push((i, Mark::Filler));
        } else if (t == "you" && next == "know" && (comma || w[i + 1].text.ends_with(',') || (i > 0 && before > 0.25)))
            || (t == "i" && next == "mean" && (starts || comma || before > 0.25))
        {
            out.push((i, Mark::Filler));
            out.push((i + 1, Mark::Filler));
            i += 1;
        } else if (t == "kind" || t == "sort") && next == "of" && !["a", "the", "this", "that", "what", "any", "some", "every", "one"].contains(&prev) {
            out.push((i, Mark::Hedge));
            out.push((i + 1, Mark::Hedge));
            i += 1;
        } else if HEDGES.contains(&t) || (t == "i" && next == "think") || (t == "i" && next == "guess") {
            out.push((i, Mark::Hedge));
        }
        i += 1;
    }
    out
}

/// How many separate slips there are: "you know" is one, not two.
pub fn count(m: &[(usize, Mark)], w: &[Word], kind: Mark) -> usize {
    m.iter()
        .filter(|(i, k)| {
            *k == kind && !(["know", "mean", "of"].contains(&bare(&w[*i].text).as_str()) && m.contains(&(i.wrapping_sub(1), kind)))
        })
        .count()
}
