import 'package:flutter_test/flutter_test.dart';
import 'package:pitch_coach/engine.dart';
import 'package:pitch_coach/text.dart';

List<Word> said(String s) => [for (final (i, w) in s.split(' ').indexed) Word(w, i * 0.4, i * 0.4 + 0.3)];

void main() {
  test('finds a quote whatever its punctuation', () {
    expect(locate('Shops recovered, eighty percent!', said('Twelve shops recovered eighty percent of it.')), (1, 4));
  });
  test('rejects a quote that was never said', () {
    expect(locate('shops doubled their money', said('Twelve shops recovered eighty percent.')), null);
    expect(locate('  ', said('anything')), null);
  });
  test('puts punctuation back on timed words', () {
    final w = punctuate(said('so um we help shops'), 'So, um, we help shops.');
    expect(w.map((x) => x.word).join(' '), 'So, um, we help shops.');
    expect(w.last.start, said('a b c d e').last.start);
  });
  test('writes times the way people read them', () {
    expect([clock(0), clock(9.9), clock(61), clock(180)], ['0:00', '0:09', '1:01', '3:00']);
  });
}
