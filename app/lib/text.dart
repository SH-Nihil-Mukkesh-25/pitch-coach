/// Lining up words, quotes and times. No Flutter in here, so it can be tested anywhere.
library;

import 'engine.dart';

final _notLetters = RegExp(r'[^\p{L}\p{N}]', unicode: true);
String bare(String s) => s.toLowerCase().replaceAll(_notLetters, '');

/// Timed words come without punctuation. Copy it over from the plain text, where the two line up.
List<Word> punctuate(List<Word> words, String text) {
  final tokens = text.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  var at = 0;
  return [
    for (final w in words)
      () {
        for (var j = at; j < at + 4 && j < tokens.length; j++) {
          if (bare(tokens[j]) == bare(w.word)) {
            at = j + 1;
            return Word(tokens[j], w.start, w.end);
          }
        }
        return w;
      }(),
  ];
}

String flat(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

/// The AI has no use for someone's phone number, email or links, so they are taken out first.
String withoutContacts(String s) => s
    .replaceAll(RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+'), '')
    .replaceAll(RegExp(r'(https?://|www\.)\S+|\b(linkedin|github|gitlab|behance|leetcode)\.com/\S*', caseSensitive: false), '')
    .replaceAll(RegExp(r'(?<!\d)(?!(?:19|20)\d\d\b)\+?\(?\d(?:[ .()-]{0,2}\d){9,13}\b'), '')
    .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

String clock(num s) => '${s ~/ 60}:${(s % 60).floor().toString().padLeft(2, '0')}';

/// Find where a quote was really said. Returns null if the model made it up.
(int, int)? locate(String quote, List<Word> words) {
  final q = quote.split(RegExp(r'\s+')).map(bare).where((t) => t.isNotEmpty).toList(), w = [for (final x in words) bare(x.word)];
  if (q.isEmpty) return null;
  for (var i = 0; i + q.length <= w.length; i++) {
    var same = true;
    for (var k = 0; same && k < q.length; k++) {
      same = w[i + k] == q[k];
    }
    if (same) return (i, i + q.length - 1);
  }
  return null;
}
