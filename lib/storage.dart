import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

class Storage {
  late Directory root;
  late Directory chatsDir;
  late Directory imagesDir;

  Future<void> init() async {
    final base = await getApplicationSupportDirectory();
    root = Directory(p.join(base.path, 'ai_code_chat'));
    chatsDir = Directory(p.join(root.path, 'chats'));
    imagesDir = Directory(p.join(root.path, 'images'));
    await chatsDir.create(recursive: true);
    await imagesDir.create(recursive: true);
  }

  File get _settingsFile => File(p.join(root.path, 'settings.json'));

  Future<AppSettings> loadSettings() async {
    try {
      if (await _settingsFile.exists()) {
        final j = jsonDecode(await _settingsFile.readAsString());
        return AppSettings.fromJson(Map<String, dynamic>.from(j as Map));
      }
    } catch (_) {}
    return AppSettings.defaults();
  }

  Future<void> saveSettings(AppSettings s) async {
    try {
      await _settingsFile.writeAsString(jsonEncode(s.toJson()));
    } catch (_) {}
  }

  Future<List<ChatSession>> loadChats() async {
    final out = <ChatSession>[];
    await for (final e in chatsDir.list()) {
      if (e is File && e.path.endsWith('.json')) {
        try {
          final j = jsonDecode(await e.readAsString());
          out.add(ChatSession.fromJson(Map<String, dynamic>.from(j as Map)));
        } catch (_) {}
      }
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<void> saveChat(ChatSession c) async {
    try {
      await File(p.join(chatsDir.path, '${c.id}.json'))
          .writeAsString(jsonEncode(c.toJson()));
    } catch (_) {}
  }

  Future<void> deleteChat(ChatSession c) async {
    try {
      final f = File(p.join(chatsDir.path, '${c.id}.json'));
      if (await f.exists()) await f.delete();
      for (final m in c.messages) {
        for (final name in m.images) {
          final img = imageFile(name);
          if (await img.exists()) await img.delete();
        }
      }
    } catch (_) {}
  }

  Future<String> saveImage(Uint8List bytes, String ext) async {
    final name = '${newId()}.$ext';
    await File(p.join(imagesDir.path, name)).writeAsBytes(bytes);
    return name;
  }

  File imageFile(String name) => File(p.join(imagesDir.path, name));
}
