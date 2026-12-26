/// Past sessions, kept on this phone only. Sound is never stored.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'coach.dart';
import 'engine.dart';

class Session {
  Session({required this.id, required this.title, required this.report, required this.words, this.coaching, this.decision});
  final int id;
  final String title;
  final Report report;
  final List<Word> words;
  final Coaching? coaching;
  final String? decision;

  Map<String, Object?> toJson() =>
      {'id': id, 'title': title, 'report': report.json, 'words': words, 'coaching': coaching, 'decision': decision};
  static Session read(Map<String, dynamic> j) => Session(
        id: j['id'] as int,
        title: j['title'] as String,
        report: Report(j['report'] as Map<String, dynamic>),
        words: [for (final w in j['words'] as List) Word.from(w as Map<String, dynamic>)],
        coaching: j['coaching'] == null ? null : Coaching.read(j['coaching'] as Map<String, dynamic>),
        decision: j['decision'] as String?,
      );
}

Future<Directory> _dir() async => Directory('${(await getApplicationSupportDirectory()).path}/sessions').create(recursive: true);

Future<void> saveSession(Session s) async {
  final f = File('${(await _dir()).path}/${s.id}.json'), tmp = File('${f.path}.tmp');
  // Write beside it first, so a crash never leaves half a file.
  await tmp.writeAsString(jsonEncode(s));
  await tmp.rename(f.path);
}

Future<void> removeSession(int id) async {
  final f = File('${(await _dir()).path}/$id.json');
  if (await f.exists()) await f.delete();
}

Future<List<Session>> sessions() async {
  final out = <Session>[];
  await for (final f in (await _dir()).list()) {
    if (f is! File || !f.path.endsWith('.json')) continue;
    try {
      out.add(Session.read(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
    } catch (_) {/* skip a damaged file */}
  }
  return out..sort((a, b) => b.id.compareTo(a.id));
}
