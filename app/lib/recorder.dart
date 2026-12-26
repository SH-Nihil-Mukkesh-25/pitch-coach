/// The microphone, the engine and the recording, shared by Speak, Slides and Judge.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import 'engine.dart';

const rate = 16000;
const cues = ['', 'You have gone quiet. Carry on.', 'Slow down a little.', 'Let your voice move more.', 'Speak up a bit.'];

class Problem implements Exception {
  const Problem(this.text);
  final String text;
  @override
  String toString() => text;
}

String explain(Object e) => e is Problem ? e.text : 'Something went wrong. Try again.';

class Recorder extends ChangeNotifier {
  Recorder([this.onLive]);
  final void Function(Live)? onLive;

  final _mic = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  Engine? _engine;
  final _kept = BytesBuilder(copy: false);
  final _heard = <double>[];
  int? _odd;
  bool _hold = false, _gone = false;

  /// The last ten seconds for the moving line: loudness, and semitones from this speaker's middle pitch.
  final points = <(double, double?)>[];
  Live live = Live.rest;
  bool on = false;

  double get seconds => _kept.length / 2 / rate;

  Future<void> start() async {
    if (!await _mic.hasPermission()) {
      throw const Problem('The microphone is blocked. Allow it for Pitch Coach in your phone settings.');
    }
    _engine?.dispose();
    try {
      _engine = Engine(rate.toDouble());
    } on ArgumentError {
      throw const Problem('The voice engine is missing from this build. See "Build the app" in the README.');
    }
    _kept.clear();
    _heard.clear();
    points.clear();
    _odd = null;
    _hold = false;
    live = Live.rest;
    final stream = await _mic.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: rate,
      numChannels: 1,
      // Automatic volume would hide the very thing we measure. Echo removal keeps the judge's voice out.
      autoGain: false,
      noiseSuppress: false,
      echoCancel: true,
    ));
    on = true;
    _sub = stream.listen(_take);
    _tell();
  }

  void _take(Uint8List raw) {
    if (_hold || !on) return;
    // A block can end in the middle of a sample.
    final bytes = _odd == null ? raw : (Uint8List(raw.length + 1)..[0] = _odd!..setAll(1, raw));
    final whole = bytes.length & ~1;
    _odd = bytes.length.isOdd ? bytes.last : null;
    final pcm = Uint8List.fromList(Uint8List.sublistView(bytes, 0, whole));
    _kept.add(pcm);
    final view = ByteData.sublistView(pcm), samples = Float32List(whole ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = view.getInt16(i * 2, Endian.little) / 32768;
    }
    for (var i = 0; i < samples.length; i += 800) {
      live = _engine!.push(Float32List.sublistView(samples, i, min(i + 800, samples.length)));
      if (live.hz > 0) _heard.add(live.hz);
      if (_heard.length > 400) _heard.removeRange(0, 100);
      final mid = _heard.isEmpty ? 1.0 : ([..._heard]..sort())[_heard.length ~/ 2];
      points.add((live.db, live.hz > 0 ? 12 * log(live.hz / mid) / ln2 : null));
    }
    if (points.length > 400) points.removeRange(0, points.length - 200);
    _tell();
    onLive?.call(live);
  }

  /// Stop listening for a moment, while the judge speaks.
  void hold(bool value) => _hold = value;

  Uint8List sound([double from = 0, double? to]) {
    final all = _kept.toBytes(), n = all.length ~/ 2;
    final a = (from * rate).floor().clamp(0, n), b = to == null ? n : (to * rate).floor().clamp(a, n);
    return Uint8List.sublistView(all, a * 2, b * 2);
  }

  Report report([List<Word> words = const []]) => _engine!.report(words);

  Future<void> stop() async {
    on = false;
    await _sub?.cancel();
    _sub = null;
    await _mic.stop();
    _tell();
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    on = false;
    _sub?.cancel();
    _mic.dispose();
    _engine?.dispose();
    _engine = null;
    super.dispose();
  }
}

/// 16-bit mono sound with a WAV header.
Uint8List wav(Uint8List pcm) {
  final h = ByteData(44);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      h.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVEfmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, 1, Endian.little);
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  text(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return Uint8List(44 + pcm.length)
    ..setAll(0, h.buffer.asUint8List())
    ..setAll(44, pcm);
}
