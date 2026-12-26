/// Pieces shared by the screens.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'ai.dart';
import 'coach.dart';
import 'engine.dart';
import 'interviews.dart';
import 'look.dart';
import 'native.dart' as native;
import 'occasions.dart';
import 'recorder.dart';
import 'voice_line.dart';

/// The key everyone shares.
final access = ValueNotifier<Access?>(null);

class Page extends StatelessWidget {
  const Page({super.key, required this.children, this.center = false});
  final List<Widget> children;
  final bool center;
  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 48), children: [
              for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 22), child: center ? Center(child: c) : c),
            ]),
          ),
        ),
      );
}

class ProblemBox extends StatelessWidget {
  const ProblemBox(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: l.fill, border: Border(left: BorderSide(color: l.ink, width: 6))),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );
  }
}

class Busy extends StatelessWidget {
  const Busy(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 3, color: Look.of(context).ink)),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
      ]);
}

class Choice<T> extends StatelessWidget {
  const Choice({super.key, required this.title, required this.options, required this.value, required this.onPick});
  final String title;
  final Map<T, String> options;
  final T value;
  final void Function(T) onPick;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (title.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final o in options.entries)
          Semantics(
            selected: o.key == value,
            button: true,
            child: Material(
              color: o.key == value ? Look.mark : Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: o.key == value ? l.ink : l.rule, width: 1.5)),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(o.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text(o.value, style: TextStyle(fontWeight: FontWeight.w600, color: o.key == value ? Look.onMark : l.ink)),
                ),
              ),
            ),
          ),
      ]),
    ]);
  }
}

/// Interview, presentation or pitch, side by side.
class OccasionPicker extends StatelessWidget {
  const OccasionPicker({super.key, required this.onPick});
  final void Function(Occasion) onPick;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
      Text('What are you getting ready for?', style: t.titleMedium),
      DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: l.rule, width: 1.5), borderRadius: BorderRadius.circular(12)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Row(children: [
            for (final o in Occasion.values)
              Expanded(
                // The longest word gets a little more room, so it never wraps on a small phone.
                flex: o == Occasion.presentation ? 12 : 9,
                child: Semantics(
                  selected: o == occasion.value,
                  button: true,
                  child: Material(
                    color: o == occasion.value ? Look.mark : Colors.transparent,
                    child: InkWell(
                      onTap: () => onPick(o),
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(fit: BoxFit.scaleDown, child: Text(o.title, style: TextStyle(fontWeight: FontWeight.w600, color: o == occasion.value ? Look.onMark : l.ink))),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
      Text(occasion.value.line, style: t.bodySmall),
    ]);
  }
}

/// Which kind of interview. Opens a list, so ten choices do not fill a small screen.
class KindPicker extends StatelessWidget {
  const KindPicker({super.key});
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), t = Theme.of(context).textTheme;
    return ValueListenableBuilder(
      valueListenable: kind,
      builder: (context, now, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
        Text('Which interview?', style: t.titleMedium),
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final k = await showModalBottomSheet<Kind>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              backgroundColor: l.paper,
              builder: (context) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 20, 8, 24), children: [
                for (final k in kinds)
                  ListTile(
                    title: Text(k.name, style: t.titleMedium),
                    subtitle: Text(k.line, style: t.bodySmall),
                    trailing: k == now ? Icon(Icons.check, color: l.ink) : null,
                    onTap: () => Navigator.pop(context, k),
                  ),
              ]),
            );
            if (k != null) pickKind(k);
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(border: Border.all(color: l.soft), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [Expanded(child: Text(now.name, style: t.titleMedium)), Icon(Icons.expand_more, color: l.ink)]),
          ),
        ),
        Text(now.line, style: t.bodySmall),
      ]),
    );
  }
}

/// How well the question was answered, part by part, and a better answer built from their own facts.
class AnswerView extends StatelessWidget {
  const AnswerView(this.a, {super.key});
  final AnswerCheck a;
  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Did you answer it?', style: t.titleLarge),
      const SizedBox(height: 8),
      Text.rich(TextSpan(children: [
        TextSpan(text: ' ${a.score} out of 10. ', style: TextStyle(fontWeight: FontWeight.w800, backgroundColor: a.score < 6 ? Look.mark : null, color: a.score < 6 ? Look.onMark : null)),
        TextSpan(text: ' ${a.why}'),
      ]), style: t.bodyLarge),
      const SizedBox(height: 14),
      for (final p in a.parts)
        Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: l.rule))),
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 3, right: 12), child: Icon(p.there ? Icons.circle : Icons.circle_outlined, size: 18, color: l.ink)),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('${p.there ? 'There.' : 'Missing.'} ${p.note}', style: t.bodySmall),
              ]),
            ),
          ]),
        ),
      const SizedBox(height: 14),
      Text('A stronger answer, from your own facts', style: t.titleMedium),
      const SizedBox(height: 8),
      Better(a.stronger),
      if (RegExp(r'\[.+?\]').hasMatch(a.stronger))
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('Fill the [brackets] yourself. You did not mention those facts, so check the rest too.', style: t.bodySmall)),
    ]);
  }
}

/// The question being answered: take another, or type your own.
class QuestionCard extends StatefulWidget {
  const QuestionCard({super.key});
  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  bool _own = false;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        decoration: BoxDecoration(color: Look.of(context).fill, borderRadius: BorderRadius.circular(14)),
        child: ListenableBuilder(
          listenable: Listenable.merge([question, kind, prep]),
          builder: (context, _) {
            final t = Theme.of(context).textTheme, q = question.value, list = prep.value.questions(kind.value), source = list.where((x) => x.q == q).firstOrNull?.source;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
              if (_own)
                TextField(controller: _text, autofocus: true, maxLength: 240, onChanged: (v) => v.trim().isEmpty ? null : question.value = v, decoration: const InputDecoration(labelText: 'Your question', counterText: ''))
              else ...[
                Semantics(liveRegion: true, child: Text(q, style: t.titleLarge!.copyWith(fontSize: 25))),
                if (source != null) Text(source, style: t.bodySmall),
              ],
              Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                OutlinedButton(
                  onPressed: () => setState(() {
                    _own = false;
                    question.value = nextQuestion(list, q);
                  }),
                  child: Text(_own ? 'Pick one for me' : 'Another question'),
                ),
                if (!_own)
                  TextButton(
                    onPressed: () => setState(() {
                      _own = true;
                      _text.clear();
                    }),
                    child: const Text('Type my own'),
                  ),
              ]),
            ]);
          },
        ),
      );
}

/// The question on screen while someone answers it. Yellow while it is being asked.
class Asked extends StatelessWidget {
  const Asked(this.text, {super.key, this.loud = false});
  final String text;
  final bool loud;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: loud ? Look.mark : null, borderRadius: BorderRadius.circular(12)),
          child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge!.copyWith(color: loud ? Look.onMark : null)),
        ),
      );
}

/// A yellow strip when there is something to say, an empty one of the same height when not.
class Cue extends StatelessWidget {
  const Cue(this.text, {super.key, this.loud = false});
  final String text;
  final bool loud;
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: loud ? Look.mark : null, borderRadius: BorderRadius.circular(12)),
          child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium!.copyWith(fontSize: 20, color: loud ? Look.onMark : null)),
        ),
      );
}

class Clock extends StatelessWidget {
  const Clock(this.time, this.limit, {super.key});
  final double time;
  final int limit;
  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(text: clock(time), children: [TextSpan(text: '  of ${clock(limit)}', style: Theme.of(context).textTheme.bodySmall!.copyWith(fontSize: 18, letterSpacing: 0))]),
        style: Theme.of(context).textTheme.displayLarge!.copyWith(fontSize: 58),
      );
}

class Gauges extends StatelessWidget {
  const Gauges(this.live, {super.key});
  final Live live;
  @override
  Widget build(BuildContext context) {
    final ready = live.wpm > 0, l = Look.of(context);
    Widget one(String name, String value, String unit, bool hot) => Expanded(
          child: Container(
            color: hot ? Look.mark : null,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Column(children: [
              Text(name, style: TextStyle(fontSize: 15, color: hot ? Look.onMark : l.soft)),
              Text(value, style: TextStyle(fontSize: 27, height: 1.25, fontWeight: FontWeight.w800, color: hot ? Look.onMark : l.ink)),
              Text(unit, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.2, color: hot ? Look.onMark : l.soft)),
            ]),
          ),
        );
    return DecoratedBox(
      decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: l.rule))),
      child: Row(children: [
        one('Pace', ready ? '${(live.wpm / 5).round() * 5}' : '–', 'words a minute', live.wpm > 185),
        one('Melody', ready ? live.melody.toStringAsFixed(1) : '–', 'semitones', ready && live.melody < 1.3),
        one('Quiet for', live.silence > 0.4 && live.time > 1 ? live.silence.toStringAsFixed(1) : '0', 'seconds', live.time > 1 && live.silence > 3),
      ]),
    );
  }
}

({String title, String now, String aim}) _part(String name, Report r) => switch (name) {
      'pace' => (title: 'Pace', now: '${r.wpm} words a minute', aim: '120 to 165 is easy to follow'),
      'melody' => (title: 'Melody', now: '${r.melody.toStringAsFixed(1)} semitones of movement', aim: 'under 2.4 starts to sound flat'),
      'pauses' => () {
          final quiet = r.pauses.fold(0.0, (n, p) => n + p.$2 - p.$1), long = r.pauses.where((p) => p.$2 - p.$1 > 3).length;
          final share = quiet + r.speaking > 0 ? (100 * quiet / (quiet + r.speaking)).round() : 0;
          return (title: 'Pauses', now: '${r.pauses.length} pauses, $share% of the time${long > 0 ? ', $long too long' : ''}', aim: '10 to 28% silence gives people time to think');
        }(),
      'endings' => (title: 'Endings', now: r.faded.isEmpty ? 'every sentence landed' : '${r.faded.length} sentences faded out', aim: 'the last word should be heard'),
      _ => (title: 'Clean words', now: '${r.fillers} fillers, ${r.repeats} repeats', aim: 'about 1 in every 100 words is fine'),
    };

class ReportView extends StatefulWidget {
  const ReportView({super.key, required this.report, required this.words, this.sound, this.coaching, this.last});
  final Report report;
  final List<Word> words;
  final Uint8List? sound;
  final Coaching? coaching;
  final int? last;
  @override
  State<ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends State<ReportView> {
  double? _at;
  Timer? _tick;
  String? _file;

  Future<void> _play(double from) async {
    try {
      final path = _file ??= '${(await getTemporaryDirectory()).path}/take.wav';
      await File(path).writeAsBytes(wav(widget.sound!));
      final start = from < 0 ? 0.0 : from;
      await native.play(path, start);
      if (!mounted) return;
      setState(() => _at = start);
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(milliseconds: 60), (_) async {
        final t = await native.playedTo();
        if (!mounted) return;
        if (t == null) _tick?.cancel();
        setState(() => _at = t);
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The recording could not be played.')));
    }
  }

  void _stop() {
    _tick?.cancel();
    native.stopPlaying();
    setState(() => _at = null);
  }

  @override
  void dispose() {
    _tick?.cancel();
    native.stopPlaying();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report, t = Theme.of(context).textTheme, l = Look.of(context), c = widget.coaching, seek = widget.sound == null ? null : _play;
    final last = widget.last, fast = [for (final (i, w) in r.pace.indexed) if (w > 185) (i * 10.0, i * 10.0 + 10)];
    final kinds = [if (r.flat.isNotEmpty) 'flat stretches', if (r.faded.isNotEmpty) 'endings that faded', if (fast.isNotEmpty) 'rushed parts'];
    final quoted = {for (final n in c?.notes ?? const <Note>[]) for (var i = n.from; i <= n.to; i++) i};
    final marks = r.marks;
    Widget gap(double h) => SizedBox(height: h);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (r.score == null) ...[
        Text('Too short to score', style: t.titleLarge),
        Text('Talk for at least 15 seconds and you will get one.', style: t.bodySmall),
      ] else ...[
        Text.rich(TextSpan(text: '${r.score}', children: [TextSpan(text: '  out of 100', style: t.bodySmall!.copyWith(fontSize: 17, letterSpacing: 0))]),
            style: t.displayLarge!.copyWith(fontSize: 96, height: 1, letterSpacing: -5)),
        if (last != null) Text(last == r.score ? 'Same as last time' : '${(r.score! - last).abs()} ${r.score! > last ? 'better' : 'lower'} than last time', style: t.bodySmall),
        gap(14),
        for (final p in r.parts)
          () {
            final x = _part(p.name, r), hot = p.score < 60, ink = hot ? Look.onMark : l.ink;
            return Container(
              decoration: BoxDecoration(color: hot ? Look.mark : null, border: Border(top: BorderSide(color: l.rule))),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(x.title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17, color: ink)),
                    Text(x.now, style: TextStyle(color: ink)),
                    Text(x.aim, style: TextStyle(fontSize: 14.5, color: hot ? Look.onMark : l.soft)),
                  ]),
                ),
                Text('${p.score}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: ink)),
              ]),
            );
          }(),
      ],
      if (c?.answer != null) ...[gap(34), AnswerView(c!.answer!)],
      gap(34),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Your voice', style: t.titleLarge),
        if (seek != null) OutlinedButton(onPressed: _at == null ? () => seek(0) : _stop, child: Text(_at == null ? 'Play it back' : 'Stop')),
      ]),
      VoiceLine(report: r, highlights: [...r.flat, for (final p in r.faded) (p.$2 - 0.7, p.$2), ...fast], at: _at, onSeek: seek),
      Text('Height is pitch, thickness is loudness, gaps are pauses.${kinds.isEmpty ? '' : ' Marked: ${kinds.join(', ')}.'}${seek == null ? '' : ' Tap the line to hear that moment.'}', style: t.bodySmall),
      if (c != null) ...[
        gap(34),
        Text('What to work on', style: t.titleLarge),
        gap(8),
        Text(c.heard, style: t.bodyLarge),
        for (final (i, n) in c.notes.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 32, child: Text('${i + 1}', style: t.titleLarge!.copyWith(fontSize: 27, height: 1))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(n.say),
                  InkWell(
                    onTap: seek == null ? null : () => seek(n.start - 0.3),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text('“${n.quote}”  ${clock(n.start)}', style: t.bodySmall!.copyWith(decoration: seek == null ? null : TextDecoration.underline))),
                  ),
                  if (n.better != null) Better('Try: ${n.better}'),
                ]),
              ),
            ]),
          ),
        if (c.missing != null) Padding(padding: const EdgeInsets.only(top: 18), child: Text('Never said: ${c.missing}', style: const TextStyle(fontWeight: FontWeight.w600))),
      ],
      if (widget.words.isNotEmpty) ...[
        gap(34),
        Text('What you said', style: t.titleLarge),
        gap(8),
        Text.rich(TextSpan(children: [
          for (final (i, w) in widget.words.indexed)
            TextSpan(
              text: '${w.word} ',
              style: switch (marks[i]) {
                'filler' || 'repeat' => const TextStyle(backgroundColor: Look.mark, color: Look.onMark),
                'hedge' => const TextStyle(decoration: TextDecoration.underline, decorationStyle: TextDecorationStyle.dotted),
                _ => quoted.contains(i) ? const TextStyle(decoration: TextDecoration.underline) : null,
              },
            ),
        ]), style: t.bodyLarge!.copyWith(height: 1.7)),
        gap(8),
        Text('Yellow is a filler or a repeat. Dotted is a hedge, like “maybe”.${c == null ? '' : ' Underlined is quoted in the notes.'}', style: t.bodySmall),
      ],
    ]);
  }
}

class Better extends StatelessWidget {
  const Better(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Container(decoration: const BoxDecoration(border: Border(left: BorderSide(color: Look.mark, width: 4))), padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2), child: Text(text));
}

Future<void> openKeySheet(BuildContext context) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, backgroundColor: Look.of(context).paper, builder: (_) => const _KeySheet());

class _KeySheet extends StatefulWidget {
  const _KeySheet();
  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  final _key = TextEditingController();
  Provider _p = access.value?.provider ?? Provider.groq;
  bool _busy = false;
  String _problem = '';

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _problem = '';
    });
    try {
      final a = await check(_p, _key.text.trim());
      await KeyStore.save(a);
      access.value = a;
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _problem = explain(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, had = access.value;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 26, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
        Text('Use your own AI key', style: t.titleLarge),
        Text('Your key goes from this phone straight to ${_p.title}, and nowhere else. There is no Pitch Coach server that could see it. It is kept in Android’s encrypted storage.'),
        Choice(title: '', options: {for (final p in Provider.values) p: p.title}, value: _p, onPick: (p) => setState(() => _p = p)),
        Text('${_p.note} Get a key at ${_p.keys}', style: t.bodySmall),
        TextField(controller: _key, obscureText: true, autocorrect: false, enableSuggestions: false, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'API key')),
        if (_problem.isNotEmpty) ProblemBox(_problem),
        Row(children: [
          Expanded(child: FilledButton(onPressed: _busy || _key.text.trim().isEmpty ? null : _save, child: Text(_busy ? 'Checking…' : 'Save key'))),
          if (had != null)
            TextButton(
              onPressed: () async {
                await KeyStore.save(null);
                access.value = null;
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Remove it'),
            ),
        ]),
      ]),
    );
  }
}
