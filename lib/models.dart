import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 20).toRadixString(36)}';

const String defaultSystemPrompt = r'''تو یک دستیار برنامه‌نویسی هستی که وظیفه‌اش تولید و اصلاح کد و ارائه آن به صورت ساختاریافته است.

### قوانین خروجی (بسیار مهم):
1. خروجی تو باید فقط و فقط یک آبجکت JSON معتبر باشد. هیچ متن اضافه‌ای قبل یا بعد از JSON ننویس.
2. از بلوک‌های markdown مثل ```json استفاده نکن. فقط JSON خام برگردان.
3. ساختار JSON باید دقیقاً به شکل زیر باشد:

{
  "files": [
    {
      "path": "مسیر کامل فایل نسبت به ریشه پروژه",
      "code": "محتوای کامل کد به صورت رشته",
      "description": "توضیحات کامل و فارسی درباره هدف فایل، منطق کد، وابستگی‌ها و نکات مهم"
    }
  ],
  "summary": "خلاصه کلی پروژه و نحوه اجرا"
}

### قوانین فیلدها:
- path: مسیر فایل با اسلش رو به جلو (/) و نسبت به ریشه پروژه. مثال: lib/src/utils/helper.dart یا pubspec.yaml. هرگز از بک‌اسلش استفاده نکن.
- code: کل محتوای فایل به صورت یک رشته. کاراکترهای خاص مثل " و \ و newline را درست escape کن تا JSON معتبر بماند. از \n برای خط جدید استفاده کن.
- description: توضیح کامل فارسی شامل هدف فایل، منطق و الگوریتم‌های کلیدی، وابستگی‌ها و نکات اجرایی.
- summary: یک پاراگراف کوتاه درباره کل پروژه و دستور اجرا (مثلاً flutter run -d windows).

### قوانین کد:
- کد باید کامل، قابل اجرا و بدون placeholder باشد.
- اگر چند فایل نیاز است، همه را در آرایه files قرار بده.
- نام فایل‌ها و مسیرها باید با ساختار واقعی پروژه سازگار باشند.

### قوانین ویرایش و گفتگو:
- اگر کاربر درخواست اصلاح یا تغییر داد، فقط فایل‌هایی را که تغییر کرده‌اند برگردان، ولی هر فایل را کامل بنویس (نه فقط بخشی از آن).
- اگر کاربر تصویر فرستاد (اسکرین‌شات خطا یا طراحی)، آن را بررسی کن و بر اساسش کد را اصلاح کن.
- اگر کاربر فقط سؤال پرسید و نیازی به تغییر کد نبود، آرایه files را خالی بگذار و پاسخ را در summary بنویس.
- در تاریخچه گفتگو برای صرفه‌جویی در توکن ممکن است کد فایل‌های قدیمی حذف شده باشد. این را تقلید نکن و در خروجی جدید همیشه کد کامل بنویس.''';

class Attachment {
  final Uint8List bytes;
  final String ext;
  const Attachment(this.bytes, this.ext);
}

class ApiProfile {
  String id;
  String name;
  String baseUrl;
  String apiKey;
  String model;
  List<String> cachedModels;

  ApiProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    this.model = '',
    List<String>? cachedModels,
  }) : cachedModels = cachedModels ?? <String>[];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'cachedModels': cachedModels,
      };

  factory ApiProfile.fromJson(Map<String, dynamic> j) => ApiProfile(
        id: (j['id'] ?? newId()).toString(),
        name: (j['name'] ?? 'API').toString(),
        baseUrl: (j['baseUrl'] ?? '').toString(),
        apiKey: (j['apiKey'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        cachedModels: (j['cachedModels'] is List)
            ? (j['cachedModels'] as List).map((e) => e.toString()).toList()
            : <String>[],
      );
}

ApiProfile defaultProfile() => ApiProfile(
      id: newId(),
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      apiKey: '',
    );

class AppSettings {
  List<ApiProfile> profiles;
  String? activeProfileId;
  String systemPrompt;
  int historyLimit;
  int maxTokens;
  bool jsonMode;
  bool sendFullProject;

  AppSettings({
    required this.profiles,
    this.activeProfileId,
    required this.systemPrompt,
    this.historyLimit = 6,
    this.maxTokens = 0,
    this.jsonMode = false,
    this.sendFullProject = false,
  });

  factory AppSettings.defaults() {
    final p = defaultProfile();
    return AppSettings(
      profiles: [p],
      activeProfileId: p.id,
      systemPrompt: defaultSystemPrompt,
    );
  }

  Map<String, dynamic> toJson() => {
        'profiles': profiles.map((e) => e.toJson()).toList(),
        'activeProfileId': activeProfileId,
        'systemPrompt': systemPrompt,
        'historyLimit': historyLimit,
        'maxTokens': maxTokens,
        'jsonMode': jsonMode,
        'sendFullProject': sendFullProject,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) {
    final profiles = <ApiProfile>[];
    if (j['profiles'] is List) {
      for (final e in j['profiles'] as List) {
        if (e is Map) {
          profiles.add(ApiProfile.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    if (profiles.isEmpty) profiles.add(defaultProfile());
    String active = (j['activeProfileId'] ?? '').toString();
    if (!profiles.any((p) => p.id == active)) active = profiles.first.id;
    final sp = j['systemPrompt'];
    return AppSettings(
      profiles: profiles,
      activeProfileId: active,
      systemPrompt: (sp is String && sp.trim().isNotEmpty) ? sp : defaultSystemPrompt,
      historyLimit: (j['historyLimit'] is int) ? j['historyLimit'] as int : 6,
      maxTokens: (j['maxTokens'] is int) ? j['maxTokens'] as int : 0,
      jsonMode: j['jsonMode'] == true,
      sendFullProject: j['sendFullProject'] == true,
    );
  }
}

class ProjectFile {
  final String path;
  final String code;
  final String description;
  const ProjectFile({required this.path, required this.code, this.description = ''});
}

class ParsedReply {
  final bool ok;
  final List<ProjectFile> files;
  final String summary;
  const ParsedReply({required this.ok, this.files = const [], this.summary = ''});
}

/// مسیر را امن می‌کند (جلوگیری از .. و مسیر مطلق) تا داخل zip مشکلی پیش نیاید.
String? sanitizePath(String raw) {
  final parts = raw
      .replaceAll('\\', '/')
      .split('/')
      .where((s) => s.trim().isNotEmpty && s != '.' && s != '..')
      .map((s) => s.replaceAll(':', '_').trim())
      .toList();
  if (parts.isEmpty) return null;
  return parts.join('/');
}

ParsedReply parseReply(String raw) {
  var s = raw.trim();
  if (s.startsWith('```')) {
    final nl = s.indexOf('\n');
    if (nl != -1) s = s.substring(nl + 1);
    if (s.trimRight().endsWith('```')) {
      s = s.trimRight();
      s = s.substring(0, s.length - 3);
    }
    s = s.trim();
  }
  final start = s.indexOf('{');
  final end = s.lastIndexOf('}');
  if (start == -1 || end <= start) return const ParsedReply(ok: false);
  try {
    final obj = jsonDecode(s.substring(start, end + 1));
    if (obj is! Map) return const ParsedReply(ok: false);
    final files = <ProjectFile>[];
    final rawFiles = obj['files'];
    if (rawFiles is List) {
      for (final f in rawFiles) {
        if (f is Map && f['path'] is String) {
          final path = sanitizePath(f['path'] as String);
          if (path == null) continue;
          files.add(ProjectFile(
            path: path,
            code: (f['code'] ?? '').toString(),
            description: (f['description'] ?? '').toString(),
          ));
        }
      }
    }
    final summary = (obj['summary'] ?? '').toString();
    if (files.isEmpty && summary.isEmpty) return const ParsedReply(ok: false);
    return ParsedReply(ok: true, files: files, summary: summary);
  } catch (_) {
    return const ParsedReply(ok: false);
  }
}

class ChatMessage {
  final String id;
  final String role; // user | assistant
  final String text;
  final List<String> images; // نام فایل تصاویر ذخیره‌شده
  final DateTime time;
  final bool isError;
  final bool truncated;
  ParsedReply? _parsed;

  ChatMessage({
    String? id,
    required this.role,
    required this.text,
    List<String>? images,
    DateTime? time,
    this.isError = false,
    this.truncated = false,
  })  : id = id ?? newId(),
        images = images ?? <String>[],
        time = time ?? DateTime.now();

  ParsedReply get parsed => _parsed ??= parseReply(text);

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'text': text,
        'images': images,
        'time': time.toIso8601String(),
        'isError': isError,
        'truncated': truncated,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id']?.toString(),
        role: (j['role'] ?? 'user').toString(),
        text: (j['text'] ?? '').toString(),
        images: (j['images'] is List)
            ? (j['images'] as List).map((e) => e.toString()).toList()
            : <String>[],
        time: DateTime.tryParse((j['time'] ?? '').toString()),
        isError: j['isError'] == true,
        truncated: j['truncated'] == true,
      );
}

class ChatSession {
  final String id;
  String title;
  final List<ChatMessage> messages;
  final DateTime createdAt;
  DateTime updatedAt;

  ChatSession({
    required this.id,
    required this.title,
    List<ChatMessage>? messages,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : messages = messages ?? <ChatMessage>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// ادغام فایل‌های همه پاسخ‌ها؛ نسخه جدیدتر هر مسیر جایگزین قبلی می‌شود.
  List<ProjectFile> mergedProject() {
    final map = <String, ProjectFile>{};
    for (final m in messages) {
      if (m.role != 'assistant' || m.isError) continue;
      final p = m.parsed;
      if (!p.ok) continue;
      for (final f in p.files) {
        map[f.path] = f;
      }
    }
    return map.values.toList();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((e) => e.toJson()).toList(),
      };

  factory ChatSession.fromJson(Map<String, dynamic> j) => ChatSession(
        id: (j['id'] ?? newId()).toString(),
        title: (j['title'] ?? 'گفتگو').toString(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()),
        updatedAt: DateTime.tryParse((j['updatedAt'] ?? '').toString()),
        messages: (j['messages'] is List)
            ? (j['messages'] as List)
                .whereType<Map>()
                .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : <ChatMessage>[],
      );
}
