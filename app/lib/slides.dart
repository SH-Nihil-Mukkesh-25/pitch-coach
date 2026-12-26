import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Page;

import 'ai.dart';
import 'coach.dart';
import 'engine.dart';
import 'judge.dart';
import 'look.dart';
import 'native.dart' as native;
import 'occasions.dart';
import 'parts.dart';
import 'recorder.dart';
import 'store.dart';

class SlidesScreen extends StatefulWidget {
  const SlidesScreen({super.key, required this.toJudge});
  final VoidCallback toJudge;
  @override
  State<SlidesScreen> createState() => _SlidesScreenState();
}

class _SlidesScreenState extends State<SlidesScreen> {
  final _rec = Recorder();
  native.Deck? _deck;
  List<SlideNote> _notes = const [];
  var _judge = occasion.value == Occasion.pitch ? JudgeKind.investor : JudgeKind.professor;
  int _total = occasion.value == Occasion.pitch ? 180 : 300, _at = 0;
  List<double> _spent = const [];
  double _since = 0;
  Report? _report;
  List<Word> _words = const [];
  Uint8List? _sound;
  String _busy = '', _problem = '';

  @override
  void dispose() {
    _rec.dispose();
    super.dispose();
  }

  Future<void> _try(String busy, Future<void> Function() work) async {
    setState(() {
      _busy = busy;
      _problem = '';
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => _problem = explain(e));
    }
    if (mounted) setState(() => _busy = '');
  }

  Future<void> _pick() => _try('Opening your slides', () async {
        final d = await native.pickDeck();
        if (d == null || !mounted) return;
        setState(() {
          _deck = d;
          _notes = const [];
          _report = null;
        });
      });

  Future<void> _review() async {
    final a = access.value, d = _deck!;
    if (a == null) return openKeySheet(context);
    await _try('Reading slide 1 of ${d.slides.length}', () async {
      final n = await reviewSlides(a, d.slides, _total, _judge, (n) {
        if (mounted && n < d.slides.length) setState(() => _busy = 'Reading slide ${n + 1} of ${d.slides.length}');
      });
      if (mounted) setState(() => _notes = n);
    });
  }

  Future<void> _rehearse() => _try('', () async {
        await _rec.start();
        unawaited(native.keepAwake(true));
        setState(() {
          _at = 0;
          _since = 0;
          _spent = List.filled(_deck!.slides.length, 0);
          _report = null;
        });
      });

  void _go(int to) => setState(() {
        final now = _rec.seconds;
        _spent[_at] += now - _since;
        _since = now;
        _at = to;
      });

  Future<void> _finish() async {
    _go(_at);
    await _rec.stop();
    unawaited(native.keepAwake(false));
    var r = _rec.report(), words = const <Word>[];
    setState(() {
      _report = r;
      _words = words;
      _sound = _rec.sound();
    });
    final a = access.value;
    if (a != null && r.speaking > 1) {
      await _try('Writing down what you said', () async {
        words = await transcribe(a, _sound!, r.spoken);
        r = _rec.report(words);
        if (mounted) {
          setState(() {
            _report = r;
            _words = words;
          });
        }
      });
    }
    await saveSession(Session(id: DateTime.now().millisecondsSinceEpoch, title: _deck!.name, report: r, words: words));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_rec, access]),
        builder: (context, _) {
          final t = Theme.of(context).textTheme, l = Look.of(context), d = _deck, r = _report;
          Widget wide(Widget b) => SizedBox(width: double.infinity, child: b);
          Widget picture(Uint8List bytes, int i) => Container(
                decoration: BoxDecoration(border: Border.all(color: l.rule), borderRadius: BorderRadius.circular(8)),
                clipBehavior: Clip.antiAlias,
                child: Image.memory(bytes, semanticLabel: 'Slide ${i + 1}', gaplessPlayback: true),
              );
          if (_rec.on && d != null) {
            final left = _notes.isEmpty ? null : _notes[_at].seconds - (_spent[_at] + _rec.live.time - _since), more = _at + 1 < d.slides.length;
            return Page(children: [
              Center(child: Clock(_rec.live.time, _total)),
              picture(d.slides[_at], _at),
              if (left != null) Cue(left < 0 ? '${(-left).round()} seconds over on this slide' : '${left.round()} seconds left on this slide', loud: left < 0),
              Row(spacing: 10, children: [
                OutlinedButton(onPressed: _at == 0 ? null : () => _go(_at - 1), child: const Text('Back')),
                Expanded(child: FilledButton(onPressed: more ? () => _go(_at + 1) : _finish, child: Text(more ? 'Next slide' : 'I’m done'))),
              ]),
              if (more) Center(child: TextButton(onPressed: _finish, child: const Text('Stop here'))),
              Center(child: Text(cues[_rec.live.cue], style: t.titleMedium)),
            ]);
          }
          if (r != null && d != null) {
            final top = [1.0, ..._spent, for (final n in _notes) n.seconds.toDouble()].reduce((a, b) => a > b ? a : b);
            return Page(children: [
              Text(d.name, style: t.headlineMedium),
              if (_problem.isNotEmpty) ProblemBox(_problem),
              if (_busy.isNotEmpty) Busy(_busy),
              Text('Time on each slide', style: t.titleLarge),
              Column(children: [
                for (final (i, s) in _spent.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(children: [
                      SizedBox(width: 26, child: Text('${i + 1}')),
                      Expanded(
                        child: SizedBox(
                          height: 22,
                          child: LayoutBuilder(
                            builder: (_, b) => Stack(clipBehavior: Clip.none, children: [
                              Container(color: l.fill),
                              Container(width: b.maxWidth * s / top, color: _notes.isNotEmpty && s > _notes[i].seconds * 1.35 ? Look.mark : l.ink),
                              if (_notes.isNotEmpty) Positioned(left: b.maxWidth * _notes[i].seconds / top, top: -3, bottom: -3, child: Container(width: 3, color: l.soft)),
                            ]),
                          ),
                        ),
                      ),
                      SizedBox(width: 48, child: Text('${s.round()}s', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
                    ]),
                  ),
              ]),
              if (_notes.isNotEmpty) Text('The small line is the time each slide was given. Yellow ran well over.', style: t.bodySmall),
              ReportView(report: r, words: _words, sound: _sound),
              wide(FilledButton(onPressed: _rehearse, child: const Text('Go again'))),
              wide(OutlinedButton(onPressed: () => setState(() => _report = null), child: const Text('Back to the slides'))),
            ]);
          }
          if (d == null) {
            return Page(children: [
              Text('Bring your slides.', style: t.displayLarge),
              Text('For class presentations, project reviews and pitch decks. Choose a PDF and get one clear fix per slide, words to say, and a time for each. Then rehearse against the clock.', style: t.bodyLarge),
              if (_problem.isNotEmpty) ProblemBox(_problem),
              if (_busy.isNotEmpty) Busy(_busy) else wide(FilledButton(onPressed: _pick, child: const Text('Choose a PDF'))),
              Text('Up to 20 slides. It opens on your phone.', style: t.bodySmall),
            ]);
          }
          return Page(children: [
            Text(d.name, style: t.headlineMedium),
            Choice(title: 'Who is it for?', options: {for (final j in JudgeKind.values) j: j.title}, value: _judge, onPick: (j) => setState(() => _judge = j)),
            Choice(
              title: 'How long do you have?', options: const {120: '2 min', 180: '3 min', 300: '5 min', 600: '10 min'}, value: _total,
              onPick: (v) => setState(() {
                _total = v;
                if (_notes.isNotEmpty) _notes = shareOut(_notes, v);
              }),
            ),
            if (_problem.isNotEmpty) ProblemBox(_problem),
            if (_busy.isNotEmpty)
              Busy(_busy)
            else ...[
              if (_notes.isEmpty) wide(FilledButton(onPressed: _review, child: Text(access.value == null ? 'Add your key for a review' : 'Review my slides'))),
              wide(_notes.isEmpty ? OutlinedButton(onPressed: _rehearse, child: const Text('Rehearse')) : FilledButton(onPressed: _rehearse, child: const Text('Rehearse'))),
              if (_notes.isNotEmpty)
                wide(OutlinedButton(
                  onPressed: () {
                    deckForJudge.value = [for (final (i, n) in _notes.indexed) 'Slide ${i + 1}: ${n.point}'].join('\n');
                    widget.toJudge();
                  },
                  child: const Text('Take questions on these'),
                )),
              TextButton(onPressed: _pick, child: const Text('Change file')),
            ],
            for (final (i, s) in d.slides.indexed)
              Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                picture(s, i),
                if (_notes.isEmpty)
                  Text('Slide ${i + 1}', style: t.bodySmall)
                else ...[
                  Text(_notes[i].point, style: t.titleMedium),
                  Text(_notes[i].fix),
                  Better('Say: ${_notes[i].say}'),
                  Text('${_notes[i].seconds} seconds', style: t.bodySmall),
                ],
              ]),
          ]);
        },
      );
}
