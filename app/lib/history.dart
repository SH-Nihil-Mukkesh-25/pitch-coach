import 'package:flutter/material.dart' hide Page;

import 'look.dart';
import 'parts.dart';
import 'store.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<Session>> _all = sessions();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _all,
        builder: (context, s) {
          final t = Theme.of(context).textTheme, l = Look.of(context), all = s.data;
          if (all == null) return const SizedBox();
          final scores = [for (final x in all.take(20).toList().reversed) if (x.report.score != null) x.report.score!];
          return Page(children: [
            Text(all.isEmpty ? 'Nothing here yet.' : 'How you are doing', style: t.displayLarge),
            if (all.isEmpty) Text('Every session you finish is kept here, on this phone only.', style: t.bodyLarge),
            if (scores.length > 1) ...[
              Semantics(label: 'Scores over time, from ${scores.first} to ${scores.last}', child: CustomPaint(size: const Size(double.infinity, 110), painter: _Trend(scores, l))),
              Text('Your last ${scores.length} scores. The latest is ${scores.last}.', style: t.bodySmall),
            ],
            Column(children: [
              for (final x in all)
                InkWell(
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _Past(x)));
                    if (mounted) setState(() => _all = sessions());
                  },
                  child: Container(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: l.rule))),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.title, style: t.titleMedium),
                          Text('${_day(x.id)}, ${x.report.duration.round()} seconds', style: t.bodySmall),
                        ]),
                      ),
                      Text(x.report.score?.toString() ?? 'Too short', style: x.report.score == null ? t.bodySmall : t.titleLarge),
                    ]),
                  ),
                ),
            ]),
          ]);
        },
      );
}

String _day(int id) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final d = DateTime.fromMillisecondsSinceEpoch(id);
  return '${d.day} ${m[d.month - 1]}, ${d.hour}:${d.minute.toString().padLeft(2, '0')}';
}

class _Past extends StatelessWidget {
  const _Past(this.s);
  final Session s;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: Colors.transparent),
        body: Page(children: [
          Text(s.title, style: Theme.of(context).textTheme.headlineMedium),
          if (s.decision != null) Text(s.decision!, style: Theme.of(context).textTheme.bodyLarge),
          ReportView(report: s.report, words: s.words, coaching: s.coaching),
          TextButton(
            onPressed: () async {
              await removeSession(s.id);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Delete this session'),
          ),
        ]),
      );
}

class _Trend extends CustomPainter {
  _Trend(this.scores, this.look);
  final List<int> scores;
  final Look look;
  @override
  void paint(Canvas c, Size s) {
    Offset at(int i) => Offset(8 + i / (scores.length - 1) * (s.width - 16), s.height - 8 - scores[i] / 100 * (s.height - 16));
    final line = Paint()..color = look.ink..strokeWidth = 3..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    for (var i = 0; i < scores.length; i++) {
      if (i > 0) c.drawLine(at(i - 1), at(i), line);
    }
    for (var i = 0; i < scores.length; i++) {
      final now = i == scores.length - 1;
      c.drawCircle(at(i), now ? 7 : 4, Paint()..color = now ? Look.mark : look.ink);
      if (now) c.drawCircle(at(i), 7, line);
    }
  }

  @override
  bool shouldRepaint(_Trend old) => old.scores != scores || old.look != look;
}
