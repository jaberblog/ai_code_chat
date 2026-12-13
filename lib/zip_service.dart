import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import 'models.dart';

class ZipService {
  /// فایل‌های خروجی AI را به یک zip تبدیل می‌کند.
  static Uint8List buildZip(List<ProjectFile> files) {
    final archive = Archive();
    for (final f in files) {
      final bytes = utf8.encode(f.code);
      archive.addFile(ArchiveFile(f.path, bytes.length, bytes));
    }
    final data = ZipEncoder().encode(archive);
    if (data == null) throw Exception('ساخت zip ناموفق بود');
    return Uint8List.fromList(data);
  }

  static Future<String?> saveZip(Uint8List bytes, String suggestedName) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'ذخیره فایل zip',
      fileName: suggestedName,
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (path == null) return null;
    final out = path.toLowerCase().endsWith('.zip') ? path : '$path.zip';
    await File(out).writeAsBytes(bytes);
    return out;
  }

  /// ذخیره مستقیم فایل‌ها در یک پوشه (بدون zip).
  static Future<String?> saveToFolder(List<ProjectFile> files) async {
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'پوشه مقصد را انتخاب کن',
    );
    if (dir == null) return null;
    for (final f in files) {
      final file = File(p.join(dir, f.path));
      await file.parent.create(recursive: true);
      await file.writeAsString(f.code);
    }
    return dir;
  }
}
