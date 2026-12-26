/// Writes lib/kinds.dart from the website's list, so both ask the same questions.
/// Run it from app/ after changing the list: dart run tool/kinds.dart
library;

import 'dart:convert';
import 'dart:io';

void main() {
  final all = jsonDecode(File('../web/src/interviews.json').readAsStringSync()) as Map<String, dynamic>;
  String q(Object? s) => "'${'$s'.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
  final out = StringBuffer('''/// Made by tool/kinds.dart from web/src/interviews.json. Change it there.
library;

class Kind {
  const Kind(this.id, this.name, this.line, this.wants, this.parts, this.questions);
  final String id, name, line, wants;
  final List<String> parts, questions;
}

const kinds = [
''');
  all.forEach((id, k) {
    out.writeln('  Kind(${q(id)}, ${q(k['name'])}, ${q(k['line'])}, ${q(k['wants'])}, [${(k['parts'] as List).map(q).join(', ')}], [');
    for (final x in k['questions'] as List) {
      out.writeln('    ${q(x)},');
    }
    out.writeln('  ]),');
  });
  out.writeln('];');
  File('lib/kinds.dart').writeAsStringSync('$out');
}
