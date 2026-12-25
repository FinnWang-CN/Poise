import 'dart:io';
import 'dart:typed_data';

String _photoPath(String dirPath, String photoId) =>
    '$dirPath${Platform.pathSeparator}meal_photos${Platform.pathSeparator}$photoId';

Future<bool> writeMealPhotoFile(
  String dirPath,
  String photoId,
  Uint8List bytes,
) async {
  try {
    final file = File(_photoPath(dirPath, photoId));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return true;
  } catch (_) {
    return false;
  }
}

Future<Uint8List?> readMealPhotoFile(String dirPath, String photoId) async {
  try {
    final file = File(_photoPath(dirPath, photoId));
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    return bytes.isEmpty ? null : bytes;
  } catch (_) {
    return null;
  }
}

Future<void> deleteMealPhotoFile(String dirPath, String photoId) async {
  try {
    final file = File(_photoPath(dirPath, photoId));
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
