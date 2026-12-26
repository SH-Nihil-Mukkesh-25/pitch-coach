import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Page;

import 'ai.dart';
import 'coach.dart';
import 'engine.dart';
import 'interviews.dart';
import 'native.dart' as native;
import 'occasions.dart';
import 'parts.dart';
import 'recorder.dart';
import 'store.dart';
import 'voice_line.dart';

class SpeakScreen extends StatefulWidget {
  const SpeakScreen({super.key, required this.toPrep});
  final VoidCallback toPrep;
  @override
  State<SpeakScreen> createState() => _SpeakScreenState();
}

class _SpeakScreenState extends State<SpeakScreen> {
  late final _rec = Recorder((l) {
    if (l.time >= _limit) _finish();
  });
  final _topic = TextEditingController();
  bool get _interview => occasion.value == Occasion.interview;
  String get _about => (_interview ? question.value : _topic.text).trim();
  int _limit = occasion.value.time, _take = 0;
  int? _last;
  Report? _report;
  List<Word> _words = const [];
  Uint8List? _sound;
  Coaching? _coaching;
  String _busy = '', _problem = '';

  @override
  void initState() {
    super.initState();
    access.addListener(_keyChanged);
  }

  @override
  void dispose() {
    access.removeListener(_keyChanged);
    _rec.dispose();
    _topic.dispose();
    super.dispose();
  }

  /// Someone adds a key after recording: go straight on with the take they already have.
  void _keyChanged() {
    if (access.value != null && _report != null && _words.isEmpty && _report!.speaking >= 1 && _busy.isEmpty) _deepen(access.value!);
  }

  Future<void> _start() async {
    setState(() {
      _take = DateTime.now().millisecondsSinceEpoch;
      _report = null;
      _words = const [];
      _coaching = null;
      _busy = _problem = '';
    });
    try {
      await _rec.start();
      unawaited(native.keepAwake(true));
    } catch (e) {
      if (mounted) setState(() => _problem = explain(e));
    }
  }

  Future<void> _finish() async {
    if (!_rec.on) return;
    await _rec.stop();
    unawaited(native.keepAwake(false));
    final r = _rec.report(), before = await sessions();
    if (!mounted) return;
    setState(() {
      _report = r;
      _sound = _rec.sound();
      _last = before.where((s) => s.report.score != null && s.decision == null).firstOrNull?.report.score;
      if (r.speaking < 1) _problem = 'No voice was heard. Hold the phone a little closer and try again.';
    });
    if (r.speaking < 1) return;
    await _save();
    final a = access.value;
    if (a != null) await _deepen(a);
  }

  Future<void> _save() => saveSession(Session(
        id: _take,
        title: _about.isNotEmpty ? _about : _words.isEmpty ? 'Practice' : _words.take(7).map((w) => w.word).join(' '),
        report: _report!, words: _words, coaching: _coaching));

  Future<void> _deepen(Access a) async {
    final mine = _take;
    bool on() => mounted && mine == _take;
    try {
      setState(() {
        _problem = '';
        _busy = 'Writing down what you said';
      });
      final words = await transcribe(a, _sound!, _report!.spoken);
      if (!on()) return;
      setState(() {
        _words = words;
        _report = _rec.report(words);
      });
      if (words.length >= 15) {
        setState(() => _busy = 'Finding what to work on');
        final c = await coach(a, _report!, words, _about, _last, occasion.value, kind.value, prep.value.papers(4000, 1500));
        if (!on()) return;
        setState(() => _coaching = c);
      }
      await _save();
    } catch (e) {
      if (on()) setState(() => _problem = explain(e));
    }
    if (on()) setState(() => _busy = '');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _rec,
        builder: (context, _) {
          final t = Theme.of(context).textTheme, r = _report, live = _rec.live;
          if (_rec.on) {
            return Page(center: true, children: [
              if (_interview && _about.isNotEmpty) Asked(_about),
              Clock(live.time, _limit),
              LiveLine(points: _rec.points),
              Cue(cues[live.cue].isNotEmpty ? cues[live.cue] : live.time < 4 ? 'Listening. Start whenever you like.' : '', loud: live.cue > 0),
              Gauges(live),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: _finish, child: const Text('I’m done'))),
            ]);
          }
          if (r != null) {
            return Page(children: [
              Text(_about.isEmpty ? occasion.value.untitled : _about, style: t.headlineMedium),
              if (_problem.isNotEmpty) ProblemBox(_problem),
              if (_problem.isNotEmpty && access.value != null && r.speaking >= 1) OutlinedButton(onPressed: () => _deepen(access.value!), child: const Text('Try that part again')),
              if (_busy.isNotEmpty) Busy(_busy),
              if (r.speaking >= 1) ReportView(report: r, words: _words, sound: _sound, coaching: _coaching, last: _last),
              if (access.value == null && r.speaking >= 1) ...[
                Text('Everything above was measured on this phone, with no AI. Add your own key to get your words written out, fillers marked, and three things to fix.', style: t.bodyLarge),
                OutlinedButton(onPressed: () => openKeySheet(context), child: const Text('Add your key')),
              ],
              SizedBox(width: double.infinity, child: FilledButton(onPressed: _start, child: const Text('Go again'))),
              if (_interview)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => setState(() {
                      _take = 0;
                      _report = null;
                      _busy = _problem = '';
                      question.value = nextQuestion(prep.value.questions(kind.value), question.value);
                    }),
                    child: const Text('Next question'),
                  ),
                ),
            ]);
          }
          return Page(children: [
            Text('Say it out loud. See what they hear.', style: t.displayLarge),
            Text('Practise for interviews, presentations and pitches. See where you rushed, went flat, or let a sentence die.', style: t.bodyLarge),
            OccasionPicker(
              onPick: (o) => setState(() {
                occasion.value = o;
                _limit = o.time;
              }),
            ),
            if (_interview) ...const [KindPicker(), QuestionCard()] else TextField(controller: _topic, maxLength: 120, decoration: InputDecoration(labelText: '${occasion.value.ask} (optional)', counterText: '')),
            Choice(title: 'Time limit', options: {for (final s in occasion.value.times) s: '${s ~/ 60} min'}, value: _limit, onPick: (v) => setState(() => _limit = v)),
            if (_problem.isNotEmpty) ProblemBox(_problem),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _start, child: Text(_interview ? 'Start answering' : 'Start talking'))),
            Text('No key, login or internet needed to start.', style: t.bodySmall),
            if (_interview && prep.value.resume.isEmpty) TextButton(onPressed: widget.toPrep, child: const Text('Add your resume for your own questions')),
          ]);
        },
      );
}
