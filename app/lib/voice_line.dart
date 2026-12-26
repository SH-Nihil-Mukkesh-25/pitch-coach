/// The voice as an ink line: height is pitch, thickness is loudness, gaps are pauses.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'engine.dart';
import 'look.dart';

const _reach = 9.0;

void _ink(Canvas c, List<(double, double?)> pts, double Function(int) x, double mid, double scale, Color ink) {
  final p = Paint()
    ..color = ink
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  double y(double s) => mid - s.clamp(-_reach, _reach) * scale;
  var last = -9;
  for (var i = 0; i < pts.length; i++) {
    final st = pts[i].$2;
    if (st == null) continue;
    // Join across the short unvoiced sounds inside a word, but leave real pauses open.
    if (last >= 0 && i - last <= 4) {
      p.strokeWidth = i - last > 1 ? 1 : ((pts[i].$1 + 48) / 5).clamp(1.4, 7);
      c.drawLine(Offset(x(last), y(pts[last].$2!)), Offset(x(i), y(st)), p);
    }
    last = i;
  }
}

/// The last ten seconds, moving.
class LiveLine extends StatelessWidget {
  const LiveLine({super.key, required this.points});
  final List<(double, double?)> points;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Your voice, drawn as you speak',
        child: CustomPaint(size: const Size(double.infinity, 150), painter: _LivePainter(points, Look.of(context))),
      );
}

class _LivePainter extends CustomPainter {
  _LivePainter(this.points, this.look);
  final List<(double, double?)> points;
  final Look look;
  @override
  void paint(Canvas c, Size s) {
    const n = 200;
    final pts = points.length > n ? points.sublist(points.length - n) : points, mid = s.height / 2, w = s.width - 28;
    c.drawLine(Offset(0, mid), Offset(s.width, mid), Paint()..color = look.rule);
    _ink(c, pts, (i) => 14 + i / n * w, mid, 7, look.ink);
    if (pts.isEmpty) return;
    final at = Offset(14 + pts.length / n * w, mid - (pts.last.$2 ?? 0).clamp(-_reach, _reach) * 7), r = ((pts.last.$1 + 60) / 3).clamp(5.0, 13.0);
    c.drawCircle(at, r, Paint()..color = Look.mark);
    c.drawCircle(at, r, Paint()..color = look.ink..style = PaintingStyle.stroke..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_LivePainter old) => true;
}

/// A whole recording, wrapped onto rows like handwriting. Tap to hear that moment.
class VoiceLine extends StatelessWidget {
  const VoiceLine({super.key, required this.report, this.highlights = const [], this.at, this.onSeek});
  final Report report;
  final List<Span> highlights;
  final double? at;
  final void Function(double)? onSeek;
  static const _row = 90.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final per = box.maxWidth < 520 ? 12.0 : 24.0, rows = max(1, (report.duration / per).ceil());
        return GestureDetector(
          onTapUp: onSeek == null
              ? null
              : (d) => onSeek!(min(report.duration, (d.localPosition.dy / _row).floor() * per + d.localPosition.dx / box.maxWidth * per)),
          child: Semantics(
            label: 'Your voice line',
            child: CustomPaint(size: Size(box.maxWidth, rows * _row), painter: _LinePainter(report, highlights, at, per, rows, Look.of(context))),
          ),
        );
      });
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.report, this.highlights, this.at, this.per, this.rows, this.look);
  final Report report;
  final List<Span> highlights;
  final double? at;
  final double per;
  final int rows;
  final Look look;
  @override
  void paint(Canvas c, Size s) {
    final px = s.width / per, line = report.line;
    for (var r = 0; r < rows; r++) {
      final top = r * VoiceLine._row, from = r * per;
      for (final h in highlights) {
        final a = max(0.0, (h.$1 - from) * px), b = min(s.width, (h.$2 - from) * px);
        if (b > a) c.drawRect(Rect.fromLTRB(a, top + 10, max(a + 3, b), top + 70), Paint()..color = look.wash);
      }
      final i = (from * 20).round(), pts = i < line.length ? line.sublist(i, min(line.length, i + (per * 20).round())) : const <(double, double?)>[];
      _ink(c, pts, (k) => k / 20 * px, top + 40, 3.4, look.ink);
      TextPainter(
        text: TextSpan(text: '${from ~/ 60}:${(from % 60).round().toString().padLeft(2, '0')}', style: TextStyle(fontFamily: 'Schibsted', fontSize: 13, color: look.soft)),
        textDirection: TextDirection.ltr,
      )
        ..layout()
        ..paint(c, Offset(0, top + 72));
    }
    final t = at;
    if (t != null) {
      final r = t ~/ per;
      c.drawRect(Rect.fromLTWH((t - r * per) * px, r * VoiceLine._row + 6, 2, 66), Paint()..color = look.ink);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.at != at || old.report != report || old.look != look || old.per != per;
}
