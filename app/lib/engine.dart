/// The Rust voice engine, through dart:ffi. The website runs the very same code as WebAssembly.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef Span = (double from, double to);

class Live {
  const Live(this.time, this.db, this.hz, this.silence, this.wpm, this.melody, this.cue);
  static const rest = Live(0, -90, 0, 0, 0, 0, 0);
  final double time, db, hz, silence, wpm, melody;
  final int cue;
}

class Word {
  const Word(this.word, this.start, this.end);
  final String word;
  final double start, end;
  Map<String, Object> toJson() => {'w': word, 's': start, 'e': end};
  static Word from(Map<String, dynamic> j) => Word(j['w'] as String, (j['s'] as num).toDouble(), (j['e'] as num).toDouble());
}

class Report {
  Report(this.json);
  final Map<String, dynamic> json;

  double _n(String k) => (json[k] as num).toDouble();
  double get duration => _n('duration');
  double get speaking => _n('speaking');
  double get melody => _n('melody');
  int get wpm => _n('wpm').round();
  int get fillers => json['fillers'] as int;
  int get repeats => json['repeats'] as int;
  int get hedges => json['hedges'] as int;
  int? get score => (json['score'] as num?)?.round();
  List<double> get pace => [for (final v in json['pace'] as List) (v as num).toDouble()];
  List<({String name, int score})> get parts =>
      [for (final p in json['parts'] as List) (name: p['name'] as String, score: (p['score'] as num).round())];
  Map<int, String> get marks => {for (final m in json['marks'] as List) m[0] as int: m[1] as String};
  late final List<(double, double?)> line = [
    for (final p in json['line'] as List) ((p[0] as num).toDouble(), (p[1] as num?)?.toDouble()),
  ];
  List<Span> _spans(String k) =>
      [for (final s in json[k] as List) ((s[0] as num).toDouble(), (s[1] as num).toDouble())];
  List<Span> get pauses => _spans('pauses');
  List<Span> get flat => _spans('flat');
  List<Span> get faded => _spans('faded');

  /// Where the engine heard a voice: everything between the pauses.
  List<Span> get spoken {
    final first = line.indexWhere((p) => p.$2 != null), last = line.lastIndexWhere((p) => p.$2 != null);
    if (first < 0) return const [];
    final cuts = [first / 20, for (final p in pauses) ...[p.$1, p.$2], last / 20 + 0.1];
    return [for (var i = 0; i + 1 < cuts.length; i += 2) (cuts[i], cuts[i + 1])];
  }
}

final class _Handle extends Opaque {}

class Engine {
  Engine(double rate) : _e = _new(rate);

  static final DynamicLibrary _lib = Platform.isAndroid || Platform.isLinux
      ? DynamicLibrary.open('libpitch_engine.so')
      : Platform.isWindows
          ? DynamicLibrary.open('pitch_engine.dll')
          : DynamicLibrary.process();
  static final _new = _lib.lookupFunction<Pointer<_Handle> Function(Float), Pointer<_Handle> Function(double)>('pc_new');
  static final _drop = _lib.lookupFunction<Void Function(Pointer<_Handle>), void Function(Pointer<_Handle>)>('pc_drop');
  static final _push = _lib.lookupFunction<Void Function(Pointer<_Handle>, Pointer<Float>, Size),
      void Function(Pointer<_Handle>, Pointer<Float>, int)>('pc_push');
  static final _live = _lib.lookupFunction<Void Function(Pointer<_Handle>, Pointer<Float>),
      void Function(Pointer<_Handle>, Pointer<Float>)>('pc_live');
  static final _report = _lib.lookupFunction<Size Function(Pointer<_Handle>, Pointer<Uint8>, Size),
      int Function(Pointer<_Handle>, Pointer<Uint8>, int)>('pc_report');
  static final _text = _lib.lookupFunction<Pointer<Uint8> Function(Pointer<_Handle>), Pointer<Uint8> Function(Pointer<_Handle>)>('pc_text');

  static const _fields = 9;
  Pointer<_Handle> _e;

  Live push(Float32List samples) => using((arena) {
        if (samples.isNotEmpty) {
          final p = arena<Float>(samples.length);
          p.asTypedList(samples.length).setAll(0, samples);
          _push(_e, p, samples.length);
        }
        final out = arena<Float>(_fields);
        _live(_e, out);
        // time, dB, Hz, speaking, silence, wpm, melody, cue, run
        return Live(out[0], out[1], out[2], out[4], out[5], out[6], out[7].toInt());
      });

  Report report([List<Word> words = const []]) => using((arena) {
        final text = utf8.encode([
          for (final w in words) '${w.start}\t${w.end}\t${w.word.replaceAll(RegExp(r'\s+'), ' ')}',
        ].join('\n'));
        final p = arena<Uint8>(text.length + 1);
        p.asTypedList(text.length).setAll(0, text);
        final n = _report(_e, p, text.length);
        return Report(jsonDecode(utf8.decode(_text(_e).asTypedList(n))) as Map<String, dynamic>);
      });

  void dispose() {
    if (_e != nullptr) _drop(_e);
    _e = nullptr;
  }
}
