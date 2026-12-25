import 'dart:typed_data';
import 'dart:ui' as ui;

class PreparedAiPhoto {
  final Uint8List bytes;
  final String mimeType;
  final bool compressed;
  final int originalBytes;

  const PreparedAiPhoto({
    required this.bytes,
    required this.mimeType,
    required this.compressed,
    required this.originalBytes,
  });
}

String _mimeFromExtension(String? extension) {
  final ext = (extension ?? '').trim().toLowerCase().replaceFirst('.', '');
  return switch (ext) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'heif' => 'image/heif',
    _ => 'image/jpeg',
  };
}

/// Validates and automatically downscales large photos so mobile originals
/// can be sent to multimodal AI endpoints without hitting 4 MB size rejections.
Future<PreparedAiPhoto> preparePhotoForAi({
  required Uint8List bytes,
  String? extension,
  int compressThresholdBytes = 1500 * 1024,
  int maxOutputBytes = 3 * 1024 * 1024,
  int maxRawInputBytes = 25 * 1024 * 1024,
}) async {
  if (bytes.isEmpty) {
    throw const FormatException('未能读取所选图片，请换一张重试。');
  }
  if (bytes.length > maxRawInputBytes) {
    throw const FormatException('图片超过 25 MB，请选择更小的照片。');
  }

  final mime = _mimeFromExtension(extension);
  final standardMime =
      mime == 'image/jpeg' || mime == 'image/png' || mime == 'image/webp';
  if (bytes.length <= compressThresholdBytes && standardMime) {
    return PreparedAiPhoto(
      bytes: bytes,
      mimeType: mime,
      compressed: false,
      originalBytes: bytes.length,
    );
  }

  for (final targetWidth in const [1440, 1080, 800, 640]) {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final outBytes = byteData.buffer.asUint8List();
        if (outBytes.length <= maxOutputBytes) {
          return PreparedAiPhoto(
            bytes: outBytes,
            mimeType: 'image/png',
            compressed: true,
            originalBytes: bytes.length,
          );
        }
      }
    } catch (_) {
      break;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  if (bytes.length <= 4 * 1024 * 1024) {
    return PreparedAiPhoto(
      bytes: bytes,
      mimeType: mime,
      compressed: false,
      originalBytes: bytes.length,
    );
  }
  throw const FormatException('图片过大且未能压缩，请换一张较小的照片重试。');
}

/// Downscales a meal photo for persistent local storage so thumbnails and
/// full-screen previews stay fast without bloating storage.
Future<Uint8List> prepareMealPhotoForStorage(
  Uint8List bytes, {
  bool compactForWeb = false,
}) async {
  if (bytes.isEmpty) return bytes;
  final passthroughLimit = compactForWeb ? 50 * 1024 : 220 * 1024;
  if (bytes.length <= passthroughLimit) {
    return bytes;
  }

  final targetWidths = compactForWeb ? const [360, 280, 220] : const [720, 560, 420];
  final budgetBytes = compactForWeb ? 65 * 1024 : 260 * 1024;
  Uint8List? smallest;

  for (final targetWidth in targetWidths) {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final outBytes = byteData.buffer.asUint8List();
        if (smallest == null || outBytes.length < smallest.length) {
          smallest = outBytes;
        }
        if (outBytes.length <= budgetBytes) {
          return outBytes;
        }
      }
    } catch (_) {
      break;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  return smallest ?? bytes;
}
