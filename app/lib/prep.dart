import 'package:flutter/material.dart' hide Page;

import 'interviews.dart';
import 'look.dart';
import 'occasions.dart';
import 'parts.dart';
import 'recorder.dart';
import 'store.dart';

/// Resume and job in, the questions they will really ask out.
class PrepScreen extends StatefulWidget {
  const PrepScreen({super.key, required this.practise, required this.interview});
  final VoidCallback practise, interview;
  @override
  State<PrepScreen> createState() => _PrepScreenState();
}

class _PrepScreenState extends State<PrepScreen> {
  final _job = TextEditingController(text: prep.value.job);
  List<Session> _past = const [];
  String _busy = '', _problem = '';

  @override
  void initState() {
    super.initState();
    sessions().then((s) {
      if (mounted) setState(() => _past = s);
    });
  }

  @override
  void dispose() {
    _job.dispose();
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

  /// New papers mean the old questions no longer fit.
  Future<void> _papers({String? name, String? resume, String? job}) {
    final p = prep.value;
    question.value = kind.value.questions.first;
    return setPrep(Prep(name: name ?? p.name, resume: resume ?? p.resume, job: job ?? p.job));
  }

  Future<void> _upload() => _try('Reading your resume', () async {
        final r = await readResume(access.value);
        if (r != null) await _papers(name: r.name, resume: r.text);
      });

  Future<void> _paste() async {
    final text = TextEditingController();
    final got = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Look.of(context).paper,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 24, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [
          Text('Paste your resume', style: Theme.of(context).textTheme.titleLarge),
          TextField(controller: text, autofocus: true, minLines: 5, maxLines: 9, maxLength: 20000, decoration: const InputDecoration(counterText: '')),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context, text.text.trim()), child: const Text('Use this'))),
        ]),
      ),
    );
    if (got == null || !mounted) return;
    if (got.length < 80) return setState(() => _problem = 'That is too short to be a resume. Paste a bit more.');
    await _papers(name: 'Pasted resume', resume: got);
  }

  Future<void> _make(bool more) async {
    final a = access.value;
    if (a == null) return openKeySheet(context);
    await _try(more ? 'Thinking of harder ones' : 'Reading it the way an interviewer would', () async {
      final k = kind.value, p = prep.value, old = p.sheets[k.id];
      final got = await prepare(a, k, p, more ? p.questions(k) : const []);
      // Something was changed while the AI was thinking, so this no longer fits.
      if (prep.value != p) return;
      final sheet = more && old != null ? Sheet(old.strong, old.gaps, [...old.questions, ...got.questions]) : got;
      question.value = got.questions.first.q;
      await setPrep(Prep(name: p.name, resume: p.resume, job: p.job, sheets: {...p.sheets, k.id: sheet}));
    });
  }

  void _open(String q, VoidCallback go) {
    occasion.value = Occasion.interview;
    question.value = q;
    go();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([prep, kind, access]),
        builder: (context, _) {
          final t = Theme.of(context).textTheme, l = Look.of(context), p = prep.value, k = kind.value, sheet = p.sheets[k.id], list = p.questions(k);
          final done = {for (final s in _past) s.title: 0};
          for (final s in _past) {
            final n = s.coaching?.answer?.score ?? 0;
            if (n > done[s.title]!) done[s.title] = n;
          }
          Widget wide(Widget b) => SizedBox(width: double.infinity, child: b);
          return Page(children: [
            Text('Know what they will ask.', style: t.displayLarge),
            Text('Add your resume and the job. You get the questions an interviewer would ask you, where they will push, and an honest way to answer.', style: t.bodyLarge),
            const KindPicker(),
            Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
              Text('Your resume', style: t.titleMedium),
              if (p.resume.isEmpty) ...[
                wide(OutlinedButton.icon(onPressed: _busy.isEmpty ? _upload : null, icon: const Icon(Icons.upload_file), label: const Text('Add your resume'))),
                Text('PDF, Word or text.', style: t.bodySmall),
                TextButton(onPressed: _paste, child: const Text('Paste it instead')),
              ] else ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: l.fill, borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: t.titleMedium),
                    Text('${p.resume.split(RegExp(r'\s+')).length} words read', style: t.bodySmall),
                  ]),
                ),
                Row(spacing: 8, children: [
                  OutlinedButton(onPressed: _busy.isEmpty ? _upload : null, child: const Text('Change it')),
                  TextButton(onPressed: () => _papers(name: '', resume: ''), child: const Text('Remove')),
                ]),
              ],
            ]),
            TextField(
              controller: _job, minLines: 3, maxLines: 8, maxLength: 8000, onChanged: (v) => _papers(job: v),
              decoration: const InputDecoration(labelText: 'The job (optional)', hintText: 'Paste the job post, or just write “Backend intern, Python”', counterText: '', alignLabelWithHint: true),
            ),
            if (_problem.isNotEmpty) ProblemBox(_problem),
            if (_busy.isNotEmpty)
              Busy(_busy)
            else if (sheet == null)
              wide(FilledButton(onPressed: access.value != null && !p.ready ? null : () => _make(false), child: Text(access.value == null ? 'Add your key to make my questions' : 'Make my questions'))),
            Text(
                'Kept on this phone only. Phone numbers, emails and links are taken out of the text before your AI sees it. A PDF is the exception: your AI account reads its pages as pictures, once.',
                style: t.bodySmall),
            if (sheet != null) ...[
              Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
                Text('In your favour', style: t.titleLarge),
                for (final x in sheet.strong) Text('•  $x'),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                Text('Where they will push', style: t.titleLarge),
                for (final g in sheet.gaps) ...[Text(g.gap, style: const TextStyle(fontWeight: FontWeight.w600)), Better(g.say)],
              ]),
            ],
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sheet == null ? 'Common questions' : 'Your questions', style: t.titleLarge),
              Text('${list.where((x) => done.containsKey(x.q)).length} of ${list.length} practised', style: t.bodySmall),
              const SizedBox(height: 10),
              for (final x in list)
                InkWell(
                  onTap: () => _open(x.q, widget.practise),
                  child: Container(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: l.rule))),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(spacing: 14, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.q, style: t.titleMedium),
                          if ((x.source ?? x.why) != null) Text(x.source ?? x.why!, style: t.bodySmall),
                        ]),
                      ),
                      Text((done[x.q] ?? 0) > 0 ? '${done[x.q]}/10' : 'Practise', style: const TextStyle(fontWeight: FontWeight.w600, decoration: TextDecoration.underline)),
                    ]),
                  ),
                ),
            ]),
            wide(FilledButton(onPressed: () => _open(list.first.q, widget.interview), child: const Text('Sit the whole interview'))),
            if (sheet != null && _busy.isEmpty) wide(OutlinedButton(onPressed: () => _make(true), child: const Text('More questions'))),
            if (p.ready)
              TextButton(
                onPressed: () {
                  _job.clear();
                  _papers(name: '', resume: '', job: '');
                },
                child: const Text('Clear everything here'),
              ),
          ]);
        },
      );
}
