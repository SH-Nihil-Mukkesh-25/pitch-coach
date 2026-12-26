/// The few things Android already does well: open a PDF, speak a sentence, play a sound.
library;

import 'package:flutter/services.dart';

import 'recorder.dart';

const _ch = MethodChannel('pitch_coach');

class Deck {
  const Deck(this.name, this.slides);
  final String name;
  final List<Uint8List> slides;
}

/// Null when the person backs out of the picker.
Future<Deck?> pickDeck() async {
  try {
    final r = await _ch.invokeMapMethod<String, Object?>('pickDeck');
    return r == null ? null : Deck(r['name']! as String, [for (final s in r['slides']! as List) s as Uint8List]);
  } on PlatformException catch (e) {
    throw Problem(e.message ?? 'That file could not be opened.');
  }
}

/// Word and text files come back as [text], a PDF as pictures of its pages. Null when the person backs out.
Future<({String name, String? text, List<Uint8List> pages})?> pickResume() async {
  try {
    final r = await _ch.invokeMapMethod<String, Object?>('pickResume');
    return r == null ? null : (name: r['name']! as String, text: r['text'] as String?, pages: [for (final p in r['pages'] as List? ?? const []) p as Uint8List]);
  } on PlatformException catch (e) {
    throw Problem(e.message ?? 'That file could not be read.');
  }
}

/// Returns when the sentence has been said.
Future<void> speak(String text) => _ch.invokeMethod<void>('speak', text).timeout(Duration(milliseconds: 4000 + text.length * 90), onTimeout: () {}).catchError((_) {});
Future<void> hush() => _ch.invokeMethod<void>('hush').catchError((_) {});
Future<void> play(String path, double from) => _ch.invokeMethod<void>('play', {'path': path, 'from': (from * 1000).round()});
Future<void> stopPlaying() => _ch.invokeMethod<void>('stop').catchError((_) {});

/// Seconds into the recording, or null when nothing is playing.
Future<double?> playedTo() async {
  final ms = await _ch.invokeMethod<int>('position');
  return ms == null ? null : ms / 1000;
}

Future<void> keepAwake(bool on) => _ch.invokeMethod<void>('awake', on).catchError((_) {});
