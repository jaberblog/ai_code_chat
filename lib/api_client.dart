import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class ChatResult {
  final String text;
  final bool truncated;
  const ChatResult(this.text, this.truncated);
}

class _Sse {
  final StringBuffer buf = StringBuffer();
  bool truncated = false;
  bool done = false;
}

class ApiClient {
  static Uri _uri(ApiProfile p, String path) {
    var base = p.baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return Uri.parse('$base$path');
  }

  static Map<String, String> _headers(ApiProfile p) => {
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Bearer ${p.apiKey.trim()}',
      };

  static String _short(String s) => s.length > 400 ? '${s.substring(0, 400)}…' : s;

  static String _errMsg(dynamic e) {
    if (e is Map && e['message'] != null) return e['message'].toString();
    return e.toString();
  }

  static String _httpError(int code, String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] != null) return 'خطا $code: ${_errMsg(j['error'])}';
    } catch (_) {}
    return 'خطا $code: ${_short(body)}';
  }

  // ───────── لیست مدل‌ها ─────────
  static Future<List<String>> fetchModels(ApiProfile p) async {
    final res = await http
        .get(_uri(p, '/models'), headers: _headers(p))
        .timeout(const Duration(seconds: 30));
    final body = utf8.decode(res.bodyBytes);
    if (res.statusCode != 200) throw ApiException(_httpError(res.statusCode, body));
    final j = jsonDecode(body);
    dynamic data;
    if (j is Map) {
      data = j['data'] ?? j['models'];
    } else {
      data = j;
    }
    if (data is! List) throw ApiException('فرمت پاسخ لیست مدل‌ها نامعتبر است.');
    final ids = <String>[];
    for (final m in data) {
      if (m is String) {
        ids.add(m);
      } else if (m is Map) {
        final id = m['id'] ?? m['name'];
        if (id != null) ids.add(id.toString());
      }
    }
    ids.sort();
    return ids;
  }

  // ───────── چت (استریم) ─────────
  static Future<ChatResult> chat({
    required http.Client client,
    required ApiProfile profile,
    required List<Map<String, dynamic>> messages,
    required int maxTokens,
    required bool jsonMode,
    void Function(int chars)? onProgress,
  }) async {
    final body = <String, dynamic>{
      'model': profile.model,
      'messages': messages,
      'stream': true,
    };
    if (maxTokens > 0) body['max_tokens'] = maxTokens;
    if (jsonMode) body['response_format'] = {'type': 'json_object'};

    final req = http.Request('POST', _uri(profile, '/chat/completions'));
    req.headers.addAll(_headers(profile));
    req.bodyBytes = utf8.encode(jsonEncode(body));

    final res = await client.send(req).timeout(const Duration(minutes: 5));

    if (res.statusCode != 200) {
      final errBody = await res.stream.bytesToString();
      throw ApiException(_httpError(res.statusCode, errBody));
    }

    final contentType = res.headers['content-type'] ?? '';
    if (!contentType.contains('text/event-stream')) {
      // سرور استریم نکرده؛ کل بدنه را می‌خوانیم.
      final txt = await res.stream.bytesToString();
      if (txt.trimLeft().startsWith('data:')) {
        final st = _Sse();
        for (final line in const LineSplitter().convert(txt)) {
          _handleSseLine(line, st);
          if (st.done) break;
        }
        return _finish(st);
      }
      return _parseFull(txt);
    }

    final st = _Sse();
    final lines = res.stream
        .timeout(const Duration(minutes: 5))
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      _handleSseLine(line, st);
      if (st.done) break;
      onProgress?.call(st.buf.length);
    }
    return _finish(st);
  }

  static ChatResult _finish(_Sse st) {
    final text = st.buf.toString();
    if (text.trim().isEmpty) {
      throw ApiException('پاسخ خالی دریافت شد (شاید مدل یا آدرس API درست نباشد).');
    }
    return ChatResult(text, st.truncated);
  }

  static void _handleSseLine(String line, _Sse st) {
    if (!line.startsWith('data:')) return;
    final data = line.substring(5).trim();
    if (data.isEmpty) return;
    if (data == '[DONE]') {
      st.done = true;
      return;
    }
    dynamic j;
    try {
      j = jsonDecode(data);
    } catch (_) {
      return;
    }
    if (j is! Map) return;
    if (j['error'] != null) throw ApiException(_errMsg(j['error']));
    final choices = j['choices'];
    if (choices is! List || choices.isEmpty) return;
    final c0 = choices[0];
    if (c0 is! Map) return;
    final delta = c0['delta'];
    if (delta is Map) {
      final content = delta['content'];
      if (content is String) st.buf.write(content);
    }
    if (c0['finish_reason'] == 'length') st.truncated = true;
  }

  static ChatResult _parseFull(String txt) {
    dynamic j;
    try {
      j = jsonDecode(txt);
    } catch (_) {
      throw ApiException('پاسخ نامعتبر از سرور: ${_short(txt)}');
    }
    if (j is Map && j['error'] != null) throw ApiException(_errMsg(j['error']));
    if (j is Map && j['choices'] is List && (j['choices'] as List).isNotEmpty) {
      final c0 = (j['choices'] as List)[0];
      if (c0 is Map) {
        final msg = c0['message'];
        final text = (msg is Map) ? _contentToString(msg['content']) : '';
        if (text.trim().isEmpty) throw ApiException('پاسخ خالی دریافت شد.');
        return ChatResult(text, c0['finish_reason'] == 'length');
      }
    }
    throw ApiException('پاسخ نامعتبر از سرور: ${_short(txt)}');
  }

  static String _contentToString(dynamic c) {
    if (c is String) return c;
    if (c is List) {
      final b = StringBuffer();
      for (final part in c) {
        if (part is Map && part['text'] is String) b.write(part['text']);
      }
      return b.toString();
    }
    return '';
  }
}
