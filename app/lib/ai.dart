/// Talks to the person's own AI account, straight from this phone. There is no server of ours.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'engine.dart';
import 'recorder.dart';
import 'text.dart';

enum Provider {
  groq('Groq', 'https://api.groq.com/openai/v1', 'console.groq.com/keys', 'Has a free plan, and it is the fastest for the judge.',
      ['whisper-large-v3-turbo', 'whisper-large-v3'], ['openai/gpt-oss-120b', 'qwen/qwen3.8-27b', 'llama-3.3-70b-versatile'], ['qwen/qwen3.8-27b'], 4),
  openai('OpenAI', 'https://api.openai.com/v1', 'platform.openai.com/api-keys', 'Needs billing turned on.',
      ['whisper-1'], ['gpt-5-mini', 'gpt-4.1-mini', 'gpt-4o-mini'], ['gpt-5-mini', 'gpt-4.1-mini', 'gpt-4o-mini'], 8);

  const Provider(this.title, this.base, this.keys, this.note, this.speech, this.text, this.vision, this.images);
  final String title, base, keys, note;
  final List<String> speech, text, vision;
  final int images;
}

class Access {
  const Access(this.provider, this.key, this.models);
  final Provider provider;
  final String key;
  final List<String> models;
  String pick(List<String> wanted) => wanted.firstWhere(models.contains, orElse: () => wanted.first);
}

/// The key lives in Android's encrypted storage.
class KeyStore {
  static const _box = FlutterSecureStorage();
  static const _slot = 'pitch-coach-key';

  static Future<Access?> load() async {
    try {
      final j = jsonDecode(await _box.read(key: _slot) ?? 'null') as Map<String, dynamic>?;
      if (j == null) return null;
      return Access(Provider.values.byName(j['provider'] as String), j['key'] as String, List<String>.from(j['models'] as List));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(Access? a) => a == null
      ? _box.delete(key: _slot)
      : _box.write(key: _slot, value: jsonEncode({'provider': a.provider.name, 'key': a.key, 'models': a.models}));
}

Future<Map<String, dynamic>> _call(Provider p, String key, http.BaseRequest Function() build) async {
  for (var tries = 0;; tries++) {
    final http.Response r;
    try {
      final request = build()..headers['Authorization'] = 'Bearer $key';
      r = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 90)));
    } on Exception catch (e) {
      if (e is SocketException || e is TimeoutException || e is http.ClientException) {
        throw Problem('Could not reach ${p.title}. Check your connection.');
      }
      rethrow;
    }
    Map<String, dynamic> body = const {};
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {/* not JSON */}
    if (r.statusCode == 200) return body;
    if ((r.statusCode == 429 || r.statusCode >= 500) && tries < 2) {
      final wait = double.tryParse(r.headers['retry-after'] ?? '') ?? 2.0 * (tries + 1);
      if (wait <= 12) {
        await Future<void>.delayed(Duration(milliseconds: (wait * 1000).round()));
        continue;
      }
    }
    if (r.statusCode == 401) throw Problem('${p.title} did not accept this key. Copy it again, or make a new one.');
    if (r.statusCode == 429) throw Problem('Your ${p.title} account has hit its limit for now. Wait a minute and try again.');
    final error = body['error'], said = error is Map ? '${error['message']}' : '${r.statusCode}';
    throw Problem('${p.title} said no: ${said.length > 180 ? said.substring(0, 180) : said}');
  }
}

Future<Access> check(Provider p, String key) async {
  final r = await _call(p, key, () => http.Request('GET', Uri.parse('${p.base}/models')));
  return Access(p, key, [for (final m in r['data'] as List? ?? const []) '${m['id']}']);
}

/// Speech models tidy up "um" unless the prompt shows them that hesitation is welcome.
const _keepFillers = 'Umm, let me think, like, hmm... Okay, uh, so basically, you know, I mean, kind of.';

/// [spoken] is where the engine heard a voice. Words outside it were made up by the model.
Future<List<Word>> transcribe(Access a, Uint8List pcm, List<Span>? spoken, [double offset = 0]) async {
  final r = await _call(a.provider, a.key, () => http.MultipartRequest('POST', Uri.parse('${a.provider.base}/audio/transcriptions'))
    ..fields.addAll({
      'model': a.pick(a.provider.speech), 'response_format': 'verbose_json', 'timestamp_granularities[]': 'word',
      'language': 'en', 'temperature': '0', 'prompt': _keepFillers,
    })
    ..files.add(http.MultipartFile.fromBytes('file', wav(pcm), filename: 'pitch.wav')));
  final words = [
    for (final w in r['words'] as List? ?? const [])
      if ('${w['word']}'.trim().isNotEmpty) Word('${w['word']}'.trim(), (w['start'] as num).toDouble(), (w['end'] as num).toDouble()),
  ];
  return [
    for (final w in punctuate(words, '${r['text'] ?? ''}'))
      if (spoken == null || spoken.any((s) => (w.start + w.end) / 2 > s.$1 - 0.4 && (w.start + w.end) / 2 < s.$2 + 0.4))
        Word(w.word, w.start + offset, w.end + offset),
  ];
}

/// Asks for JSON and only accepts an answer that [ok] can use. Tries twice.
Future<T> ask<T extends Object>(Access a, {required String system, required String user, List<Uint8List> images = const [], required T? Function(Map<String, dynamic>) ok}) async {
  final model = a.pick(images.isEmpty ? a.provider.text : a.provider.vision);
  final messages = <Map<String, Object>>[
    {'role': 'system', 'content': system},
    {
      'role': 'user',
      'content': images.isEmpty
          ? user
          : [
              {'type': 'text', 'text': user},
              for (final i in images) {'type': 'image_url', 'image_url': {'url': 'data:image/jpeg;base64,${base64Encode(i)}'}},
            ],
    },
  ];
  for (var tries = 0; tries < 2; tries++) {
    final r = await _call(a.provider, a.key, () => http.Request('POST', Uri.parse('${a.provider.base}/chat/completions'))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({
        'model': model, 'messages': messages, 'response_format': {'type': 'json_object'},
        if (model.contains('gpt-oss') || model.contains('gpt-5')) 'reasoning_effort': 'low' else 'temperature': 0.4,
      }));
    final raw = '${((r['choices'] as List?)?.firstOrNull as Map?)?['message']?['content'] ?? ''}';
    try {
      final good = ok(jsonDecode(raw.substring(raw.indexOf('{'), raw.lastIndexOf('}') + 1)) as Map<String, dynamic>);
      if (good != null) return good;
    } catch (_) {/* ask again below */}
    messages.addAll([
      {'role': 'assistant', 'content': raw},
      {'role': 'user', 'content': 'That did not match the JSON format I asked for. Reply again with only that JSON.'},
    ]);
  }
  throw const Problem('The AI gave an answer that made no sense, twice. Try once more.');
}
