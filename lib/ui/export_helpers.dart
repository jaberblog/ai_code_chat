import 'package:flutter/material.dart';

import '../models.dart';
import '../zip_service.dart';

Future<void> exportZip(BuildContext context, List<ProjectFile> files, String fileName) async {
  final messenger = ScaffoldMessenger.of(context);
  if (files.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('فایلی برای ذخیره وجود ندارد.')));
    return;
  }
  try {
    final bytes = ZipService.buildZip(files);
    final out = await ZipService.saveZip(bytes, fileName);
    if (out != null) {
      messenger.showSnackBar(SnackBar(content: Text('ذخیره شد: $out')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('خطا در ساخت zip: $e')));
  }
}

Future<void> exportFolder(BuildContext context, List<ProjectFile> files) async {
  final messenger = ScaffoldMessenger.of(context);
  if (files.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('فایلی برای ذخیره وجود ندارد.')));
    return;
  }
  try {
    final dir = await ZipService.saveToFolder(files);
    if (dir != null) {
      messenger.showSnackBar(SnackBar(content: Text('فایل‌ها در $dir ذخیره شد.')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('خطا در ذخیره: $e')));
  }
}
