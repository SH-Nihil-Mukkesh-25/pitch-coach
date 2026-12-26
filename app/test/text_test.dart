import 'package:flutter_test/flutter_test.dart';
import 'package:pitch_coach/engine.dart';
import 'package:pitch_coach/interviews.dart';
import 'package:pitch_coach/text.dart';

List<Word> said(String s) => [for (final (i, w) in s.split(' ').indexed) Word(w, i * 0.4, i * 0.4 + 0.3)];

void main() {
  test('practice questions go round, and a typed one leads back to the list', () {
    final list = const Prep().questions(kinds.first);
    var q = list.first.q;
    for (var i = 0; i < list.length; i++) {
      q = nextQuestion(list, q);
    }
    expect(q, list.first.q);
    expect(nextQuestion(list, 'Why this company?'), list.first.q);
  });
  test('takes contacts out of a resume and leaves the dates', () {
    final s = withoutContacts('Asha\nasha.r@example.com | +91 98765 43210 | linkedin.com/in/asha | https://asha.dev\n2023 - 2027, 400 users');
    expect(s.contains('@') || s.contains('98765') || s.contains('linkedin') || s.contains('asha.dev'), false);
    expect(s.contains('2023 - 2027, 400 users'), true);
  });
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
