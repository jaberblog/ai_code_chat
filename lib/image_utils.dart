import 'dart:typed_data';
import 'dart:ui' as ui;

const List<String> supportedImageExts = ['png', 'jpg', 'jpeg', 'webp', 'gif'];

String mimeForExt(String ext) {
  switch (ext.toLowerCase()) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    case 'gif':
      return 'image/gif';
    default:
      return 'image/png';
  }
}

class ProcessedImage {
  final Uint8List bytes;
  final String ext;
  const ProcessedImage(this.bytes, this.ext);
}

/// تصویر را برای کاهش مصرف توکن کوچک می‌کند (حداکثر ۱۶۰۰ پیکسل) و در صورت نیاز به PNG تبدیل می‌کند.
Future<ProcessedImage> processImage(
  Uint8List bytes,
  String ext, {
  bool forceReencode = false,
  int maxSide = 1600,
}) async {
  final e = ext.toLowerCase();
  final supported = supportedImageExts.contains(e);
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final w = frame.image.width;
    final h = frame.image.height;
    frame.image.dispose();
    codec.dispose();

    final big = w > maxSide || h > maxSide;
    if (!big && supported && !forceReencode) return ProcessedImage(bytes, e);

    ui.Codec codec2;
    if (big) {
      final scale = maxSide / (w > h ? w : h);
      final tw = (w * scale).round();
      final th = (h * scale).round();
      codec2 = await ui.instantiateImageCodec(
        bytes,
        targetWidth: tw < 1 ? 1 : tw,
        targetHeight: th < 1 ? 1 : th,
      );
    } else {
      codec2 = await ui.instantiateImageCodec(bytes);
    }
    final f2 = await codec2.getNextFrame();
    final data = await f2.image.toByteData(format: ui.ImageByteFormat.png);
    f2.image.dispose();
    codec2.dispose();
    if (data == null) return ProcessedImage(bytes, supported ? e : 'png');
    return ProcessedImage(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      'png',
    );
  } catch (_) {
    return ProcessedImage(bytes, supported ? e : 'png');
  }
}
