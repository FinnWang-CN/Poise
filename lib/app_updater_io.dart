import 'dart:io';
import 'dart:typed_data';

Future<String?> writeUpdateApkFile(
  String cacheDir,
  String fileName,
  Uint8List bytes,
) async {
  try {
    final dir = Directory('$cacheDir${Platform.pathSeparator}apk_updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    // Remove stale APKs before writing the new one to save disk space.
    try {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.apk')) {
          await entity.delete();
        }
      }
    } catch (_) {}
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final file = File('${dir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } catch (_) {
    return null;
  }
}

Future<void> deleteUpdateApkFile(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}
