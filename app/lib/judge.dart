import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Page;

import 'ai.dart';
import 'coach.dart';
import 'engine.dart';
import 'interviews.dart';
import 'look.dart';
import 'native.dart' as native;
import 'occasions.dart';
import 'parts.dart';
import 'recorder.dart';
import 'store.dart';
import 'voice_line.dart';

/// Slides carried over from the Slides tab.
final deckForJudge = ValueNotifier('');

/// A pause this long means a sentence is over and it is fair to cut in. Fast talkers who never
/// pause that long get cut off at a shorter one: judges do not wait forever.
const _breath = 0.5, _shortBreath = 0.3, _patience = 5;
const _says = ['', 'has gone quiet', 'is rushing', 'sounds flat', 'is hard to hear'];

enum _Mood { listening, thinking, talking }

class JudgeScreen extends StatefulWidget {
  const JudgeScreen({super.key, required this.toPrep});
  final VoidCallback toPrep;
  @override
  State<JudgeScreen> createState() => _JudgeScreenState();
}

class _JudgeScreenState extends State<JudgeScreen> {
  late final _rec = Recorder(_listen);
  final _about = TextEditingController();
  var _judge = deckForJudge.value.isNotEmpty && occasion.value == Occasion.interview ? JudgeKind.professor : occasion.value.judge;
  bool get _interview => _judge == JudgeKind.interviewer;
  String get _them => _judge.title.toLowerCase();
  String get _first => question.value.trim().isEmpty ? prep.value.questions(kind.value).first.q : question.value.trim();

  /// An interview is a conversation, so it runs longer and has more questions in it.
  int _minutes = 5;
  int get _limit => _interview ? _minutes * 60 : 180;
  int get _maxCuts => _interview ? (_minutes * 1.5).round() : 4;
  var _turns = <Turn>[], _words = <Word>[];
  double _from = 0, _lastCut = 0;
  int _cuts = 0, _misses = 0;
  bool _busy = false, _over = true;
  _Mood _mood = _Mood.listening;
  Report? _report;
  Uint8List? _sound;
  Verdict? _verdict;
  String _problem = '';

  String get _context => [_interview ? prep.value.papers(4000, 1500) : _about.text.trim(), deckForJudge.value].where((s) => s.isNotEmpty).join('\n');

  @override
  void dispose() {
    _over = true;
    native.hush();
    _rec.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    if (access.value == null) return openKeySheet(context);
    setState(() {
      _turns = [];
      _words = [];
      _from = _lastCut = 0;
      _cuts = _misses = 0;
      _busy = false;
      _mood = _Mood.listening;
      _report = null;
      _verdict = null;
      _problem = '';
    });
    try {
      await _rec.start();
      _over = false;
      unawaited(native.keepAwake(true));
      if (_interview) await _open();
    } catch (e) {
      if (mounted) setState(() => _problem = explain(e));
    }
  }

  /// An interviewer goes first.
  Future<void> _open() async {
    _busy = true;
    _rec.hold(true);
    _turns.add(Turn(false, _first));
    setState(() => _mood = _Mood.talking);
    try {
      await native.speak(_first);
    } finally {
      _rec.hold(false);
      _busy = false;
      if (mounted && !_over) setState(() => _mood = _Mood.listening);
    }
  }

  /// Send what was said since last time, and add it to the script.
  Future<void> _hear(Access a, double to) async {
    final from = _from;
    if (to - from < 1) return;
    final words = await transcribe(a, _rec.sound(from, to), null, from);
    _from = to;
    _words.addAll(words);
    if (words.isNotEmpty) _turns.add(Turn(true, words.map((w) => w.word).join(' ')));
  }

  Future<void> _listen(Live l) async {
    if (l.time >= _limit) return _finish();
    final a = access.value;
    if (_over || _busy || a == null || _cuts >= _maxCuts) return;
    final ripe = [l.time - _from - (_cuts > 0 ? 9 : 12), l.time - _lastCut - 9].reduce((x, y) => x < y ? x : y);
    final breath = l.silence > (ripe > _patience ? _shortBreath : _breath) && l.silence < 2.5, quiet = l.silence > 4.5 && _words.isNotEmpty;
    if (ripe < 0 || !(breath || quiet)) return;
    _busy = true;
    void mood(_Mood m) {
      if (mounted && !_over) setState(() => _mood = m);
    }

    try {
      final to = _rec.seconds;
      mood(_Mood.thinking);
      await _hear(a, to);
      final line = await interrupt(a, judge: _judge, kind: kind.value, context: _context, turns: _turns, left: _maxCuts - _cuts, cue: _says[l.cue], ended: quiet);
      _misses = 0;
      if (line != null && !_over && mounted) {
        _cuts++;
        _rec.hold(true);
        _turns.add(Turn(false, line));
        mood(_Mood.talking);
        await native.speak(line);
        _lastCut = _rec.seconds;
      }
    } catch (e) {
      // One slow answer should not end a pitch. Two in a row means something is wrong.
      if (!_over && mounted && ++_misses > 1) setState(() => _problem = explain(e));
    }
    _rec.hold(false);
    _busy = false;
    mood(_Mood.listening);
  }

  Future<void> _finish() async {
    final a = access.value;
    if (_over || a == null) return;
    _over = true;
    unawaited(native.hush());
    await _rec.stop();
    unawaited(native.keepAwake(false));
    if (!mounted) return;
    setState(() {
      _report = _rec.report();
      _sound = _rec.sound();
    });
    try {
      // Let a transcription that is already under way finish, so nothing is heard twice.
      while (_busy) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await _hear(a, _rec.seconds);
      if (!mounted) return;
      setState(() => _report = _rec.report(_words));
      if (_words.length < 12) throw const Problem('There was too little to judge. Talk for a bit longer next time.');
      final v = await verdict(a, _judge, kind.value, _context, _turns);
      if (!mounted) return;
      setState(() => _verdict = v);
      await saveSession(Session(
          id: DateTime.now().millisecondsSinceEpoch, title: '${_judge.title}: ${_interview ? kind.value.name : _about.text.trim().isEmpty ? 'practice' : _about.text.trim()}', report: _report!, words: _words, decision: v.decision));
    } catch (e) {
      if (mounted) setState(() => _problem = explain(e));
    }
  }

  Widget _script(BuildContext context) {
    final l = Look.of(context);
    return Column(children: [
      for (final x in _turns)
        Align(
          alignment: x.mine ? Alignment.centerLeft : Alignment.centerRight,
          child: Container(
            margin: EdgeInsets.fromLTRB(x.mine ? 0 : 40, 0, x.mine ? 40 : 0, 12),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
            decoration: BoxDecoration(color: x.mine ? l.fill : l.ink, borderRadius: BorderRadius.circular(14)),
            child: Text(x.text, style: TextStyle(color: x.mine ? l.ink : l.paper, fontWeight: x.mine ? null : FontWeight.w600)),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_rec, access, deckForJudge]),
        builder: (context, _) {
          final t = Theme.of(context).textTheme, v = _verdict, r = _report, asked = _turns.where((x) => !x.mine).lastOrNull?.text;
          Widget points(String title, List<String> all) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleLarge),
                if (all.isEmpty) const Text('Nothing yet.'),
                for (final p in all) Padding(padding: const EdgeInsets.only(top: 6), child: Text('•  $p')),
              ]);
          if (_rec.on) {
            return Page(center: true, children: [
              if (asked != null) Asked(asked, loud: _mood == _Mood.talking),
              Clock(_rec.live.time, _limit),
              LiveLine(points: _rec.points),
              Cue(
                switch (_mood) {
                  _Mood.talking => 'Listen to the $_them.',
                  _Mood.thinking => 'The $_them is thinking. Keep going.',
                  _Mood.listening when _rec.live.time < 5 => _interview ? 'Your turn. Follow-ups will come.' : 'Start whenever you like. The $_them will cut in when you leave an opening.',
                  _Mood.listening => 'The $_them is listening.',
                },
              ),
              if (_problem.isNotEmpty) ProblemBox(_problem),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: _finish, child: const Text('I’m done'))),
              _script(context),
            ]);
          }
          if (r != null) {
            return Page(children: [
              Text(v?.decision ?? 'The $_them is deciding', style: t.headlineMedium),
              if (_problem.isNotEmpty) ProblemBox(_problem) else if (v == null) const Busy('Weighing up what you said'),
              if (v != null) ...[
                points('What worked', v.convinced),
                points('Still in doubt', v.doubts),
                if (v.answers.isNotEmpty) Text('Your answers under pressure', style: t.titleLarge),
                for (final x in v.answers)
                  Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
                    Text(x.question, style: t.titleMedium),
                    Text('${x.score} out of 10. ${x.why}'),
                    Better('Stronger: ${x.stronger}'),
                  ]),
                Text('Be ready for this next', style: t.titleLarge),
                Text(v.next, style: t.bodyLarge),
              ],
              ReportView(report: r, words: _words, sound: _sound),
              if (_turns.isNotEmpty) ...[Text('The whole exchange', style: t.titleLarge), _script(context)],
              SizedBox(width: double.infinity, child: FilledButton(onPressed: _begin, child: const Text('Face them again'))),
            ]);
          }
          return Page(children: [
            Text(_interview ? 'Sit a practice interview.' : 'Take the hard questions early.', style: t.displayLarge),
            Text(
                _interview
                    ? 'You get a question out loud, you answer out loud, and the follow-ups come from what you just said.'
                    : 'Talk for up to three minutes. When you get vague, dodge, or drift, they interrupt out loud and you answer on the spot.',
                style: t.bodyLarge),
            Choice(title: 'Who is asking?', options: {for (final j in JudgeKind.values) j: j.title}, value: _judge, onPick: (j) => setState(() => _judge = j)),
            if (_interview) ...[
              const KindPicker(),
              const QuestionCard(),
              Choice(title: 'How long?', options: const {5: '5 min', 10: '10 min', 15: '15 min'}, value: _minutes, onPick: (m) => setState(() => _minutes = m)),
              Row(children: [
                Expanded(
                  child: Text(
                      prep.value.ready
                          ? 'They have read ${[if (prep.value.resume.isNotEmpty) 'your resume', if (prep.value.job.trim().isNotEmpty) 'the job post'].join(' and ')}.'
                          : 'They have not seen your resume yet.',
                      style: t.bodySmall),
                ),
                TextButton(onPressed: widget.toPrep, child: Text(prep.value.ready ? 'Change' : 'Add it')),
              ]),
            ] else
              TextField(controller: _about, maxLength: 300, decoration: const InputDecoration(labelText: 'What should they know first? (optional)', counterText: '')),
            if (deckForJudge.value.isNotEmpty)
              Row(children: [Expanded(child: Text('They have read your slides.', style: t.bodySmall)), TextButton(onPressed: () => deckForJudge.value = '', child: const Text('Take them away'))]),
            if (_problem.isNotEmpty) ProblemBox(_problem),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _begin, child: Text(access.value == null ? 'Add your key to start' : _interview ? 'Start the interview' : 'Walk in'))),
            Text('Earphones help, so the microphone does not hear the $_them.', style: t.bodySmall),
          ]);
        },
      );
}
