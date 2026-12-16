import 'dart:convert';
import 'package:http/http.dart' as http;
import '../env.dart';

/// Which feature is calling Gemini. Each task can have its own API key
/// (GEMINI_API_KEY_CHAT / _DISCOVER / _OFFERS) so their quotas don't collide.
enum GeminiTask { chat, discover, offers }

class GeminiSource {
  final String title, url;
  const GeminiSource(this.title, this.url);
}

class GeminiResult {
  final String text;
  final List<GeminiSource> sources;
  final bool searched; // false when web search was unavailable and the answer came without it
  const GeminiResult(this.text, this.sources, {this.searched = true});
}

class GeminiException implements Exception {
  final String message;
  final int status;
  GeminiException(this.message, {this.status = 0});
  bool get quota => status == 429;
  @override
  String toString() => message;
}

class Gemini {
  static bool get available => Env.hasGemini;

  /// Lighter model used when the main one is overloaded (503).
  static const _fallbackModel = 'gemini-flash-lite-latest';

  /// Calls Gemini, trying each configured key for [task] in turn. A key that is
  /// out of quota (429), unauthorised (401/403) or hits a server error (5xx)
  /// is skipped and the next key is tried. With [search], Gemini grounds its
  /// answer in live Google Search results and returns the pages it used.
  static Future<GeminiResult> generate({
    required GeminiTask task,
    required String system,
    required List<Map<String, dynamic>> contents,
    bool search = true,
    bool fallbackWithoutSearch = false,
  }) async {
    final keys = Env.geminiKeysFor(task.name);
    if (keys.isEmpty) throw GeminiException('No Gemini API key is set in .env.');
    try {
      return await _withModels(keys, system, contents, search);
    } on GeminiException catch (e) {
      // Web search has its own, smaller quota. When it's used up, answer without it if allowed.
      if (search && e.quota && fallbackWithoutSearch) {
        final r = await _withModels(keys, system, contents, false);
        return GeminiResult(r.text, const [], searched: false);
      }
      rethrow;
    }
  }

  /// Tries the configured model, then the lighter model if the first is overloaded.
  static Future<GeminiResult> _withModels(List<String> keys, String system, List<Map<String, dynamic>> contents, bool search) async {
    try {
      return await _call(Env.geminiModel, keys, system, contents, search);
    } on GeminiException catch (e) {
      if (e.status >= 500 && Env.geminiModel != _fallbackModel) {
        return _call(_fallbackModel, keys, system, contents, search);
      }
      rethrow;
    }
  }

  static Future<GeminiResult> _call(String model, List<String> keys, String system, List<Map<String, dynamic>> contents, bool search) async {
    final uri = Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent');
    final body = jsonEncode({
      'systemInstruction': {'parts': [{'text': system}]},
      'contents': contents,
      if (search) 'tools': [{'google_search': {}}],
    });

    String? lastError;
    var lastStatus = 0;
    for (final key in keys) {
      final http.Response res;
      try {
        res = await http
            .post(uri, headers: {'Content-Type': 'application/json', 'x-goog-api-key': key}, body: body)
            .timeout(const Duration(seconds: 60));
      } catch (e) {
        lastError = 'Could not reach Gemini ($e).';
        continue;
      }
      if (res.statusCode == 200) return _parse(res.body);
      lastError = _errorMessage(res, search: search);
      lastStatus = res.statusCode;
      final retryable = res.statusCode == 429 || res.statusCode == 401 || res.statusCode == 403 || res.statusCode >= 500;
      if (!retryable) break; // e.g. 404 model retired: another key won't help
    }
    throw GeminiException(lastError ?? 'Gemini request failed.', status: lastStatus);
  }

  static GeminiResult _parse(String raw) {
    final data = jsonDecode(raw);
    final cand = (data['candidates'] as List?)?.firstOrNull;
    final parts = (cand?['content']?['parts'] as List?) ?? const [];
    final text = parts.map((p) => p['text']).whereType<String>().join().trim();
    if (text.isEmpty) throw GeminiException('Gemini returned an empty reply.');
    final chunks = (cand?['groundingMetadata']?['groundingChunks'] as List?) ?? const [];
    final sources = <GeminiSource>[
      for (final c in chunks)
        if (c['web']?['uri'] is String) GeminiSource((c['web']['title'] ?? 'Source').toString(), c['web']['uri'] as String),
    ];
    return GeminiResult(text, sources);
  }

  static String _errorMessage(http.Response res, {bool search = false}) {
    var msg = '';
    try {
      msg = (jsonDecode(res.body)['error']?['message'] ?? '').toString();
    } catch (_) {}
    switch (res.statusCode) {
      case 429:
        return search
            ? 'Live web search is out of free quota for now. It resets daily; enabling billing on the Gemini key removes this limit.'
            : 'Gemini quota used up for now (429). Wait a minute and try again.';
      case 503:
        return 'Gemini is busy right now (503). Try again in a moment.';
      case 404:
        return 'Gemini model "${Env.geminiModel}" is not available (404). Change GEMINI_MODEL in .env. $msg'.trim();
      case 400:
      case 401:
      case 403:
        return 'Gemini rejected the request (${res.statusCode}). Check the API key. $msg'.trim();
      default:
        return 'Gemini error ${res.statusCode}. $msg'.trim();
    }
  }

  /// Pulls the first JSON object/array out of a model reply (tolerates ``` fences and prose).
  static dynamic extractJson(String text) {
    final t = text.replaceAll(RegExp(r'```(?:json)?'), '');
    final starts = [t.indexOf('{'), t.indexOf('[')].where((i) => i >= 0).toList();
    if (starts.isEmpty) throw GeminiException('Gemini did not return structured data.');
    final s = starts.reduce((a, b) => a < b ? a : b);
    final close = t[s] == '{' ? '}' : ']';
    final e = t.lastIndexOf(close);
    if (e <= s) throw GeminiException('Gemini did not return structured data.');
    return jsonDecode(t.substring(s, e + 1));
  }
}
