import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'image_utils.dart';
import 'models.dart';
import 'storage.dart';

class AppState extends ChangeNotifier {
  final Storage storage = Storage();
  AppSettings settings = AppSettings.defaults();
  final List<ChatSession> chats = [];
  ChatSession? current;

  bool sending = false;
  String? generatingChatId;
  int streamedChars = 0;
  int lastTokenEstimate = 0;

  http.Client? _client;
  bool _cancelled = false;
  Timer? _saveTimer;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  // ───────── راه‌اندازی ─────────
  Future<void> init() async {
    await storage.init();
    settings = await storage.loadSettings();
    chats
      ..clear()
      ..addAll(await storage.loadChats());
    current = null;
    newChat();
  }

  ApiProfile? get activeProfile {
    for (final p in settings.profiles) {
      if (p.id == settings.activeProfileId) return p;
    }
    return settings.profiles.isNotEmpty ? settings.profiles.first : null;
  }

  // ───────── تنظیمات ─────────
  void scheduleSettingsSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
      storage.saveSettings(settings);
    });
  }

  void touch() {
    scheduleSettingsSave();
    notifyListeners();
  }

  void addProfile() {
    final p = ApiProfile(
      id: newId(),
      name: 'API ${settings.profiles.length + 1}',
      baseUrl: 'https://api.openai.com/v1',
      apiKey: '',
    );
    settings.profiles.add(p);
    settings.activeProfileId = p.id;
    touch();
  }

  void deleteProfile(String id) {
    if (settings.profiles.length <= 1) return;
    settings.profiles.removeWhere((p) => p.id == id);
    if (settings.activeProfileId == id) {
      settings.activeProfileId = settings.profiles.first.id;
    }
    touch();
  }

  void setActiveProfile(String id) {
    settings.activeProfileId = id;
    touch();
  }

  void setModel(ApiProfile p, String model) {
    p.model = model;
    touch();
  }

  void resetPrompt() {
    settings.systemPrompt = defaultSystemPrompt;
    touch();
  }

  /// null یعنی موفق؛ در غیر این صورت متن خطا.
  Future<String?> fetchModels(ApiProfile p) async {
    if (p.baseUrl.trim().isEmpty) return 'آدرس API خالی است.';
    try {
      final ids = await ApiClient.fetchModels(p);
      p.cachedModels = ids;
      if (p.model.isEmpty && ids.isNotEmpty) p.model = ids.first;
      await storage.saveSettings(settings);
      notifyListeners();
      return null;
    } on TimeoutException {
      return 'زمان انتظار تمام شد.';
    } catch (e) {
      return _errorText(e);
    }
  }

  // ───────── گفتگوها ─────────
  void newChat() {
    final cur = current;
    if (cur != null && cur.messages.isEmpty) {
      notifyListeners();
      return;
    }
    final c = ChatSession(id: newId(), title: 'گفتگوی جدید');
    chats.insert(0, c);
    current = c;
    notifyListeners();
  }

  void selectChat(String id) {
    final cur = current;
    if (cur != null && cur.id == id) return;
    ChatSession? target;
    for (final c in chats) {
      if (c.id == id) target = c;
    }
    if (target == null) return;
    if (cur != null && cur.messages.isEmpty) chats.remove(cur);
    current = target;
    notifyListeners();
  }

  Future<void> deleteChat(ChatSession c) async {
    if (sending && generatingChatId == c.id) return;
    chats.remove(c);
    await storage.deleteChat(c);
    if (current == c) {
      current = null;
      if (chats.isNotEmpty) {
        current = chats.first;
        notifyListeners();
      } else {
        newChat();
      }
    } else {
      notifyListeners();
    }
  }

  // ───────── ارسال ─────────
  String? _validate() {
    final profile = activeProfile;
    if (profile == null) return 'هیچ API ای تنظیم نشده است.';
    if (profile.baseUrl.trim().isEmpty) return 'آدرس API خالی است (تنظیمات).';
    if (profile.apiKey.trim().isEmpty) return 'API Key وارد نشده است (تنظیمات).';
    if (profile.model.trim().isEmpty) return 'مدل انتخاب نشده است.';
    if (sending) return 'منتظر پایان پاسخ قبلی باش.';
    return null;
  }

  /// null یعنی پیام ارسال شد؛ در غیر این صورت متن خطای اعتبارسنجی.
  Future<String?> send(String text, List<Attachment> atts) async {
    final err = _validate();
    if (err != null) return err;
    if (current == null) newChat();
    final chat = current!;
    final names = <String>[];
    for (final a in atts) {
      names.add(await storage.saveImage(a.bytes, a.ext));
    }
    chat.messages.add(ChatMessage(role: 'user', text: text, images: names));
    if (chat.messages.length == 1) chat.title = _makeTitle(text);
    chat.updatedAt = DateTime.now();
    notifyListeners();
    await storage.saveChat(chat);
    unawaited(_generate(chat));
    return null;
  }

  Future<String?> retry() async {
    final chat = current;
    if (chat == null) return null;
    final err = _validate();
    if (err != null) return err;
    if (chat.messages.isNotEmpty && chat.messages.last.isError) {
      chat.messages.removeLast();
    }
    if (chat.messages.isEmpty || chat.messages.last.role != 'user') {
      notifyListeners();
      return null;
    }
    unawaited(_generate(chat));
    return null;
  }

  void cancel() {
    _cancelled = true;
    _client?.close();
  }

  Future<void> _generate(ChatSession chat) async {
    final profile = activeProfile!;
    sending = true;
    generatingChatId = chat.id;
    streamedChars = 0;
    _cancelled = false;
    notifyListeners();

    final client = http.Client();
    _client = client;
    try {
      final ctx = await _buildContext(chat);
      lastTokenEstimate = _estimateTokens(ctx);
      notifyListeners();
      final res = await ApiClient.chat(
        client: client,
        profile: profile,
        messages: ctx,
        maxTokens: settings.maxTokens,
        jsonMode: settings.jsonMode,
        onProgress: _progress,
      );
      chat.messages.add(ChatMessage(
        role: 'assistant',
        text: res.text,
        truncated: res.truncated,
      ));
    } catch (e) {
      final msg = _cancelled ? 'درخواست توسط تو متوقف شد.' : _errorText(e);
      chat.messages.add(ChatMessage(role: 'assistant', text: msg, isError: true));
    } finally {
      client.close();
      _client = null;
      sending = false;
      generatingChatId = null;
      streamedChars = 0;
      chat.updatedAt = DateTime.now();
      chats.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      notifyListeners();
      await storage.saveChat(chat);
    }
  }

  void _progress(int chars) {
    streamedChars = chars;
    final now = DateTime.now();
    if (now.difference(_lastNotify).inMilliseconds > 250) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  // ───────── ساخت کانتکست کم‌توکن ─────────
  /// قوانین صرفه‌جویی:
  /// ۱) فقط N پیام آخر ارسال می‌شود (تنظیمات).
  /// ۲) فقط آخرین پاسخ AI با کد کامل می‌رود؛ پاسخ‌های قدیمی‌تر فقط لیست فایل‌ها + خلاصه.
  /// ۳) تصویر فقط برای آخرین پیام کاربر ارسال می‌شود.
  /// ۴) تصاویر موقع افزودن به حداکثر ۱۶۰۰ پیکسل کوچک شده‌اند.
  Future<List<Map<String, dynamic>>> _buildContext(ChatSession chat) async {
    final s = settings;
    final usable = chat.messages.where((m) => !m.isError).toList();
    final limit = s.historyLimit < 1 ? 1 : s.historyLimit;
    var window = usable.length > limit ? usable.sublist(usable.length - limit) : usable;
    while (window.isNotEmpty && window.first.role != 'user') {
      window = window.sublist(1);
    }
    final lastAssistantIdx = window.lastIndexWhere((m) => m.role == 'assistant');

    final out = <Map<String, dynamic>>[
      {'role': 'system', 'content': s.systemPrompt},
    ];

    for (var i = 0; i < window.length; i++) {
      final m = window[i];
      final isLast = i == window.length - 1;
      if (m.role == 'assistant') {
        final full = (i == lastAssistantIdx) && !s.sendFullProject;
        out.add({'role': 'assistant', 'content': full ? m.text : _compactAssistant(m)});
        continue;
      }
      var text = m.text;
      if (isLast && s.sendFullProject) text += _projectBlock(chat);
      if (isLast && m.images.isNotEmpty) {
        final parts = <Map<String, dynamic>>[
          {'type': 'text', 'text': text.trim().isEmpty ? 'تصویر پیوست شد.' : text},
        ];
        for (final name in m.images) {
          final f = storage.imageFile(name);
          if (!await f.exists()) continue;
          final bytes = await f.readAsBytes();
          final mime = mimeForExt(name.split('.').last);
          parts.add({
            'type': 'image_url',
            'image_url': {'url': 'data:$mime;base64,${base64Encode(bytes)}'},
          });
        }
        out.add({'role': 'user', 'content': parts});
      } else {
        if (m.images.isNotEmpty) {
          text += '\n[${m.images.length} تصویر در این پیام پیوست شده بود]';
        }
        out.add({'role': 'user', 'content': text});
      }
    }
    return out;
  }

  String _compactAssistant(ChatMessage m) {
    final p = m.parsed;
    if (p.ok) {
      return jsonEncode({
        'files': p.files
            .map((f) => {'path': f.path, 'description': _cut(f.description, 160)})
            .toList(),
        'summary': _cut(p.summary, 500),
      });
    }
    return _cut(m.text, 600);
  }

  String _projectBlock(ChatSession chat) {
    final files = chat.mergedProject();
    if (files.isEmpty) return '';
    final b = StringBuffer(
        '\n\n[کد فعلی پروژه؛ فقط مرجع است. فقط فایل‌های تغییرکرده را کامل برگردان]\n');
    for (final f in files) {
      b.writeln('--- ${f.path} ---');
      b.writeln(f.code);
    }
    return b.toString();
  }

  String _cut(String s, int n) => s.length > n ? '${s.substring(0, n)}…' : s;

  int _estimateTokens(List<Map<String, dynamic>> ctx) {
    var chars = 0;
    var imgs = 0;
    for (final m in ctx) {
      final c = m['content'];
      if (c is String) {
        chars += c.length;
      } else if (c is List) {
        for (final part in c) {
          if (part is Map && part['type'] == 'text') {
            chars += (part['text'] as String).length;
          } else {
            imgs++;
          }
        }
      }
    }
    return (chars / 3).round() + imgs * 800;
  }

  String _makeTitle(String text) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return 'گفتگوی تصویری';
    return t.length > 40 ? '${t.substring(0, 40)}…' : t;
  }

  String _errorText(Object e) {
    if (e is ApiException) return e.message;
    if (e is TimeoutException) return 'زمان انتظار تمام شد.';
    if (e is SocketException) return 'اتصال به سرور برقرار نشد: ${e.message}';
    if (e is http.ClientException) return 'خطای شبکه: ${e.message}';
    return e.toString();
  }
}
