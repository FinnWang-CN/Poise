import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Fallback app version synced with `pubspec.yaml` (`version:` before `+`).
const String kAppVersion = '0.9.10';

const MethodChannel _appChannel = MethodChannel('com.qingheng.bodylog/app');

/// Reads the installed native app version (`versionName` on Android,
/// `CFBundleShortVersionString` on iOS), falling back to [kAppVersion]
/// on Web or when the platform channel is unavailable.
Future<String> loadRuntimeAppVersion() async {
  if (kIsWeb) return kAppVersion;
  try {
    final value = await _appChannel.invokeMethod<String>('getAppVersion');
    final trimmed = value?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }
  } catch (_) {}
  return kAppVersion;
}
