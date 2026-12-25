import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_updater_stub.dart'
    if (dart.library.io) 'app_updater_io.dart';
import 'design.dart';
import 'language.dart';

const _appChannel = MethodChannel('com.qingheng.bodylog/app');

const _kGitCodeRawManifest =
    'https://raw.gitcode.com/FinnWang/Poise/raw/main/website/release.json';
const _kGitHubRawManifest =
    'https://raw.githubusercontent.com/FinnWang-CN/Poise/main/website/release.json';
const _kGitCodeLatestApi =
    'https://api.gitcode.com/api/v5/repos/FinnWang/Poise/releases/latest';
const _kGitHubLatestApi =
    'https://api.github.com/repos/FinnWang-CN/Poise/releases/latest';
const _kGitCodeReleasesPage = 'https://gitcode.com/FinnWang/Poise/releases';
const _kGitHubReleasesPage = 'https://github.com/FinnWang-CN/Poise/releases/latest';

const _kLastCheckMsKey = 'poise.update.lastCheckMs.v1';
const _kSkippedVersionKey = 'poise.update.skippedVersion.v1';
const _kAutoCheckInterval = Duration(hours: 24);
const _kMaxApkBytes = 200 * 1024 * 1024; // 200 MB safety cap

final _sha256Re = RegExp(r'^[0-9a-fA-F]{64}$');

String normalizeVersion(String raw) {
  var v = raw.trim();
  if (v.startsWith('v') || v.startsWith('V')) v = v.substring(1);
  final plus = v.indexOf('+');
  if (plus != -1) v = v.substring(0, plus);
  final dash = v.indexOf('-');
  if (dash != -1) v = v.substring(0, dash);
  return v.trim();
}

/// Returns >0 if [a] > [b], <0 if [a] < [b], 0 if equal.
int compareSemVer(String a, String b) {
  final pa =
      normalizeVersion(a)
          .split('.')
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .toList();
  final pb =
      normalizeVersion(b)
          .split('.')
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .toList();
  final maxLen = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < maxLen; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}

bool isAllowedUpdateUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  const allowedSuffixes = [
    'github.com',
    'githubusercontent.com',
    'gitcode.com',
    'gitcode.net',
    'atomgit.com',
    'atomgit.net',
  ];
  return allowedSuffixes.any((s) => host == s || host.endsWith('.$s'));
}

String _cleanSha256(Object? raw) {
  final s = (raw ?? '').toString().trim().toLowerCase();
  return _sha256Re.hasMatch(s) ? s : '';
}

class AppReleaseInfo {
  final String version;
  final String notes;
  final String source; // 'GitCode' | 'GitHub'
  final String apkSize;
  final String apkSha256;
  final String apkUrl;
  final String apkMirrorUrl;
  final String apkV7Size;
  final String apkV7Sha256;
  final String apkV7Url;
  final String apkV7MirrorUrl;
  final String iosSize;
  final String iosSha256;
  final String iosUrl;
  final String iosMirrorUrl;
  final String releasePageUrl;

  const AppReleaseInfo({
    required this.version,
    this.notes = '',
    this.source = 'GitHub',
    this.apkSize = '',
    this.apkSha256 = '',
    this.apkUrl = '',
    this.apkMirrorUrl = '',
    this.apkV7Size = '',
    this.apkV7Sha256 = '',
    this.apkV7Url = '',
    this.apkV7MirrorUrl = '',
    this.iosSize = '',
    this.iosSha256 = '',
    this.iosUrl = '',
    this.iosMirrorUrl = '',
    this.releasePageUrl = _kGitHubReleasesPage,
  });

  static AppReleaseInfo? fromReleaseJson(
    Map<String, dynamic> j, {
    required String source,
  }) {
    final ver = normalizeVersion((j['version'] ?? '').toString());
    if (ver.isEmpty || !RegExp(r'^\d+(\.\d+)+$').hasMatch(ver)) return null;
    String safeUrl(Object? raw) {
      final s = (raw ?? '').toString().trim();
      return isAllowedUpdateUrl(s) ? s : '';
    }

    return AppReleaseInfo(
      version: ver,
      notes: (j['notes'] ?? '').toString().trim(),
      source: source,
      apkSize: (j['size'] ?? '').toString().trim(),
      apkSha256: _cleanSha256(j['sha256']),
      apkUrl: safeUrl(j['github']),
      apkMirrorUrl: safeUrl(j['mirror']),
      apkV7Size: (j['sizeV7'] ?? '').toString().trim(),
      apkV7Sha256: _cleanSha256(j['sha256V7']),
      apkV7Url: safeUrl(j['githubV7']),
      apkV7MirrorUrl: safeUrl(j['mirrorV7']),
      iosSize: (j['iosSize'] ?? '').toString().trim(),
      iosSha256: _cleanSha256(j['iosSha256']),
      iosUrl: safeUrl(j['iosGithub']),
      iosMirrorUrl: safeUrl(j['iosMirror']),
      releasePageUrl:
          source == 'GitCode'
              ? _kGitCodeReleasesPage
              : 'https://github.com/FinnWang-CN/Poise/releases/tag/v$ver',
    );
  }

  static AppReleaseInfo? fromReleasesApiJson(
    Map<String, dynamic> j, {
    required String source,
  }) {
    final rawTag = (j['tag_name'] ?? j['name'] ?? '').toString();
    final ver = normalizeVersion(rawTag);
    if (ver.isEmpty || !RegExp(r'^\d+(\.\d+)+$').hasMatch(ver)) return null;

    String apkUrl = '';
    String apkMirror = '';
    String apkSize = '';
    String apkV7Url = '';
    String apkV7Mirror = '';
    String apkV7Size = '';
    String iosUrl = '';
    String iosMirror = '';
    String iosSize = '';

    String formatMb(num? bytes) {
      if (bytes == null || bytes <= 0) return '';
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    final assets = j['assets'];
    if (assets is List) {
      for (final raw in assets) {
        if (raw is! Map) continue;
        final name = (raw['name'] ?? '').toString();
        final url = (raw['browser_download_url'] ?? '').toString().trim();
        final size = (raw['size'] as num?);
        if (!isAllowedUpdateUrl(url)) continue;
        if (name.endsWith('arm64-v8a.apk')) {
          if (source == 'GitCode') {
            apkMirror = url;
          } else {
            apkUrl = url;
          }
          apkSize = formatMb(size);
        } else if (name.endsWith('armeabi-v7a.apk')) {
          if (source == 'GitCode') {
            apkV7Mirror = url;
          } else {
            apkV7Url = url;
          }
          apkV7Size = formatMb(size);
        } else if (name.endsWith('.ipa')) {
          if (source == 'GitCode') {
            iosMirror = url;
          } else {
            iosUrl = url;
          }
          iosSize = formatMb(size);
        }
      }
    }

    final body = (j['body'] ?? '').toString().trim();
    String apkSha = '';
    String apkV7Sha = '';
    String iosSha = '';
    final shaMatches = RegExp(
      r'SHA-256[:：]\s*`?([0-9a-fA-F]{64})`?',
    ).allMatches(body);
    if (shaMatches.isNotEmpty) {
      apkSha = shaMatches.first.group(1)!.toLowerCase();
      if (shaMatches.length >= 2) {
        apkV7Sha = shaMatches.elementAt(1).group(1)!.toLowerCase();
      }
    }

    final cleanLines = <String>[];
    for (final line in const LineSplitter().convert(body)) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.startsWith('### Android') ||
          t.startsWith('### iOS') ||
          t.startsWith('**Full Changelog**')) {
        break;
      }
      if (t.startsWith('### ')) continue;
      cleanLines.add(t);
    }

    final pageUrl = (j['html_url'] ?? '').toString().trim();
    return AppReleaseInfo(
      version: ver,
      notes: cleanLines.join('\n'),
      source: source,
      apkSize: apkSize,
      apkSha256: apkSha,
      apkUrl: apkUrl,
      apkMirrorUrl: apkMirror,
      apkV7Size: apkV7Size,
      apkV7Sha256: apkV7Sha,
      apkV7Url: apkV7Url,
      apkV7MirrorUrl: apkV7Mirror,
      iosSize: iosSize,
      iosSha256: iosSha,
      iosUrl: iosUrl,
      iosMirrorUrl: iosMirror,
      releasePageUrl:
          isAllowedUpdateUrl(pageUrl)
              ? pageUrl
              : (source == 'GitCode'
                  ? _kGitCodeReleasesPage
                  : 'https://github.com/FinnWang-CN/Poise/releases/tag/v$ver'),
    );
  }

  /// Picks the best APK download options for the given device ABIs.
  ({List<String> urls, String sha256, String size, String fileName})
  resolveAndroidApk(List<String> abis) {
    final preferV7 =
        abis.isNotEmpty &&
        !abis.any((a) => a.toLowerCase().contains('arm64')) &&
        (apkV7Url.isNotEmpty || apkV7MirrorUrl.isNotEmpty);
    final urls = <String>[];
    if (preferV7) {
      if (apkV7MirrorUrl.isNotEmpty && apkV7MirrorUrl.contains('/download/')) {
        urls.add(apkV7MirrorUrl);
      }
      if (apkV7Url.isNotEmpty) urls.add(apkV7Url);
      if (apkV7MirrorUrl.isNotEmpty && !urls.contains(apkV7MirrorUrl)) {
        urls.add(apkV7MirrorUrl);
      }
      return (
        urls: urls,
        sha256: apkV7Sha256,
        size: apkV7Size,
        fileName: 'poise-$version-armeabi-v7a.apk',
      );
    }
    if (apkMirrorUrl.isNotEmpty && apkMirrorUrl.contains('/download/')) {
      urls.add(apkMirrorUrl);
    }
    if (apkUrl.isNotEmpty) urls.add(apkUrl);
    if (apkMirrorUrl.isNotEmpty && !urls.contains(apkMirrorUrl)) {
      urls.add(apkMirrorUrl);
    }
    return (
      urls: urls,
      sha256: apkSha256,
      size: apkSize,
      fileName: 'poise-$version-arm64-v8a.apk',
    );
  }

  String preferredIosUrl() {
    if (iosMirrorUrl.isNotEmpty && iosMirrorUrl.contains('/download/')) {
      return iosMirrorUrl;
    }
    if (iosUrl.isNotEmpty) return iosUrl;
    if (iosMirrorUrl.isNotEmpty) return iosMirrorUrl;
    return releasePageUrl;
  }
}

class UpdateCheckResult {
  final AppReleaseInfo? latest;
  final bool hasUpdate;
  final bool skipped;
  final String? error;

  const UpdateCheckResult({
    this.latest,
    this.hasUpdate = false,
    this.skipped = false,
    this.error,
  });
}

class AppUpdater {
  final http.Client _client;
  final bool _ownsClient;
  final Duration requestTimeout;

  AppUpdater({
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 5),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<List<String>> getSupportedAbis() async {
    if (kIsWeb) return const [];
    try {
      final list = await _appChannel
          .invokeMethod<List<dynamic>>('getSupportedAbis')
          .timeout(const Duration(milliseconds: 500));
      return list?.whereType<String>().toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> getCacheDir() async {
    if (kIsWeb) return null;
    try {
      return await _appChannel
          .invokeMethod<String>('getCacheDir')
          .timeout(const Duration(milliseconds: 500));
    } catch (_) {
      return null;
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb) return false;
    try {
      return await _appChannel
              .invokeMethod<bool>('canRequestPackageInstalls')
              .timeout(const Duration(milliseconds: 500)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openInstallUnknownAppsSettings() async {
    if (kIsWeb) return false;
    try {
      return await _appChannel
              .invokeMethod<bool>('openInstallUnknownAppsSettings')
              .timeout(const Duration(milliseconds: 800)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> installApk(String filePath) async {
    if (kIsWeb) return false;
    try {
      return await _appChannel
              .invokeMethod<bool>('installApk', {'path': filePath})
              .timeout(const Duration(seconds: 3)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openUrl(String url) async {
    if (!isAllowedUpdateUrl(url)) return false;
    if (kIsWeb) return false;
    try {
      return await _appChannel
              .invokeMethod<bool>('openUrl', {'url': url})
              .timeout(const Duration(seconds: 2)) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getSkippedVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kSkippedVersionKey);
  }

  Future<void> skipVersion(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSkippedVersionKey, normalizeVersion(version));
  }

  Future<AppReleaseInfo?> _fetchJsonInfo(
    String url, {
    required String source,
    required bool isApi,
  }) async {
    try {
      final res = await _client
          .get(
            Uri.parse(url),
            headers: {
              'Accept': 'application/json',
              'User-Agent': 'Poise-App-Updater',
            },
          )
          .timeout(requestTimeout);
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      return isApi
          ? AppReleaseInfo.fromReleasesApiJson(decoded, source: source)
          : AppReleaseInfo.fromReleaseJson(decoded, source: source);
    } catch (_) {
      return null;
    }
  }

  Future<UpdateCheckResult> checkForUpdate({
    required String currentVersion,
    bool manual = false,
    DateTime? now,
  }) async {
    if (kIsWeb) return const UpdateCheckResult();
    final prefs = await SharedPreferences.getInstance();
    final refNow = now ?? DateTime.now();
    if (!manual) {
      final lastMs = prefs.getInt(_kLastCheckMsKey);
      if (lastMs != null) {
        final elapsed = refNow.difference(
          DateTime.fromMillisecondsSinceEpoch(lastMs),
        );
        if (elapsed >= Duration.zero && elapsed < _kAutoCheckInterval) {
          return const UpdateCheckResult();
        }
      }
    }

    await prefs.setInt(_kLastCheckMsKey, refNow.millisecondsSinceEpoch);

    // Fetch raw manifests from GitCode and GitHub in parallel (zero API rate limit).
    final rawResults = await Future.wait([
      _fetchJsonInfo(_kGitCodeRawManifest, source: 'GitCode', isApi: false),
      _fetchJsonInfo(_kGitHubRawManifest, source: 'GitHub', isApi: false),
    ]);

    AppReleaseInfo? best;
    for (final info in rawResults) {
      if (info == null) continue;
      if (best == null || compareSemVer(info.version, best.version) > 0) {
        best = info;
      }
    }

    // Fallback to Releases API if both raw manifests failed.
    if (best == null) {
      final apiResults = await Future.wait([
        _fetchJsonInfo(_kGitCodeLatestApi, source: 'GitCode', isApi: true),
        _fetchJsonInfo(_kGitHubLatestApi, source: 'GitHub', isApi: true),
      ]);
      for (final info in apiResults) {
        if (info == null) continue;
        if (best == null || compareSemVer(info.version, best.version) > 0) {
          best = info;
        }
      }
    }

    if (best == null) {
      return const UpdateCheckResult(error: '暂时无法连接 GitCode 或 GitHub，请稍后重试。');
    }

    final hasUpdate = compareSemVer(best.version, currentVersion) > 0;
    if (!hasUpdate) {
      return UpdateCheckResult(latest: best, hasUpdate: false);
    }

    final skipped = prefs.getString(_kSkippedVersionKey);
    final isSkipped =
        !manual && skipped != null && normalizeVersion(skipped) == best.version;
    return UpdateCheckResult(
      latest: best,
      hasUpdate: true,
      skipped: isSkipped,
    );
  }

  /// Downloads APK with mirror fallback and strict SHA-256 verification.
  Future<({String path, String sha256, String usedUrl})> downloadVerifiedApk({
    required AppReleaseInfo info,
    required void Function(double progress, int received, int total) onProgress,
  }) async {
    final abis = await getSupportedAbis();
    final target = info.resolveAndroidApk(abis);
    final directUrls =
        target.urls.where((u) => isAllowedUpdateUrl(u) && u.endsWith('.apk')).toList();
    if (directUrls.isEmpty) {
      throw StateError('未找到可用的安装包下载地址，请前往发布页手动下载。');
    }

    final cacheDir = await getCacheDir();
    if (cacheDir == null || cacheDir.isEmpty) {
      throw StateError('无法访问应用缓存目录。');
    }

    Object? lastError;
    for (final url in directUrls) {
      try {
        final req = http.Request('GET', Uri.parse(url));
        req.headers['User-Agent'] = 'Poise-App-Updater';
        final streamed = await _client
            .send(req)
            .timeout(const Duration(seconds: 25));
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          lastError = StateError('HTTP ${streamed.statusCode}');
          continue;
        }
        final total = streamed.contentLength ?? 0;
        if (total > _kMaxApkBytes) {
          lastError = StateError('安装包体积异常');
          continue;
        }
        final builder = BytesBuilder(copy: false);
        var received = 0;
        await for (final chunk in streamed.stream.timeout(
          const Duration(seconds: 30),
        )) {
          received += chunk.length;
          if (received > _kMaxApkBytes) {
            throw StateError('安装包体积异常');
          }
          builder.add(chunk);
          final progress =
              total > 0 ? (received / total).clamp(0.0, 1.0) : -1.0;
          onProgress(progress, received, total);
        }
        final bytes = builder.takeBytes();
        if (bytes.isEmpty) {
          lastError = StateError('下载内容为空');
          continue;
        }
        final actualSha = sha256.convert(bytes).toString().toLowerCase();
        if (target.sha256.isNotEmpty && actualSha != target.sha256) {
          throw StateError('安装包 SHA-256 校验失败，已自动清理，请重试或前往官网下载。');
        }
        final path = await writeUpdateApkFile(
          cacheDir,
          target.fileName,
          bytes,
        );
        if (path == null) {
          throw StateError('写入安装包失败，请检查设备剩余空间。');
        }
        return (path: path, sha256: actualSha, usedUrl: url);
      } catch (e) {
        if (e is StateError && e.message.contains('SHA-256')) {
          rethrow;
        }
        lastError = e;
      }
    }
    throw StateError('下载安装包失败（$lastError），请前往发布页手动下载。');
  }
}

Future<void> showAppUpdateDialog(
  BuildContext context, {
  required String currentVersion,
  required AppReleaseInfo info,
  required AppUpdater updater,
}) async {
  final isAndroid = Theme.of(context).platform == TargetPlatform.android;
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder:
        (ctx) => _AppUpdateDialog(
          currentVersion: currentVersion,
          info: info,
          updater: updater,
          isAndroid: isAndroid,
        ),
  );
}

class _AppUpdateDialog extends StatefulWidget {
  final String currentVersion;
  final AppReleaseInfo info;
  final AppUpdater updater;
  final bool isAndroid;

  const _AppUpdateDialog({
    required this.currentVersion,
    required this.info,
    required this.updater,
    required this.isAndroid,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  int _received = 0;
  int _total = 0;
  String? _verifiedApkPath;
  String? _status;
  bool _needsInstallPermission = false;

  String _fmtBytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> _startAndroidUpdate() async {
    if (_downloading) return;
    if (_verifiedApkPath != null) {
      await _triggerInstall(_verifiedApkPath!);
      return;
    }
    setState(() {
      _downloading = true;
      _progress = 0;
      _received = 0;
      _total = 0;
      _status = null;
      _needsInstallPermission = false;
    });
    try {
      final res = await widget.updater.downloadVerifiedApk(
        info: widget.info,
        onProgress: (p, r, t) {
          if (!mounted) return;
          setState(() {
            _progress = p;
            _received = r;
            _total = t;
          });
        },
      );
      if (!mounted) return;
      _verifiedApkPath = res.path;
      setState(() => _downloading = false);
      await _triggerInstall(res.path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _status = e is StateError ? e.message : tr(context, '下载失败，请稍后重试。');
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    final allowed = await widget.updater.canRequestPackageInstalls();
    if (!allowed) {
      if (!mounted) return;
      setState(() {
        _needsInstallPermission = true;
        _status = tr(context, '请先开启「允许安装未知应用」，返回后点击「继续安装」。');
      });
      return;
    }
    final ok = await widget.updater.installApk(path);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _status = tr(context, '拉起系统安装器失败，请点击下方链接手动下载安装。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final info = widget.info;
    final sizeLabel = widget.isAndroid ? info.apkSize : info.iosSize;

    return AlertDialog(
      scrollable: true,
      title: Row(
        children: [
          Icon(
            CupertinoIcons.arrow_down_circle_fill,
            color: p.accentColor,
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr(context, '发现新版本 v${info.version}'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'v${normalizeVersion(widget.currentVersion)} → v${info.version}',
                style: TextStyle(
                  fontSize: 12.5,
                  color: p.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (sizeLabel.isNotEmpty)
                Text(
                  sizeLabel,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: p.secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: p.accentColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  info.source,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: p.accentColor,
                  ),
                ),
              ),
            ],
          ),
          if (info.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              info.notes,
              style: TextStyle(fontSize: 13, height: 1.45, color: p.text),
            ),
          ],
          if (!widget.isAndroid) ...[
            const SizedBox(height: 12),
            Text(
              tr(
                context,
                'iOS 未签名 IPA 请通过 Sideloadly / AltStore / SideStore / TrollStore 覆盖安装，原有记录会保留。',
              ),
              style: TextStyle(fontSize: 12, color: p.secondary, height: 1.4),
            ),
          ],
          if (_downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            const SizedBox(height: 6),
            Text(
              _total > 0
                  ? '${tr(context, '正在下载并校验…')} ${_fmtBytes(_received)} / ${_fmtBytes(_total)}'
                  : '${tr(context, '正在下载并校验…')} ${_fmtBytes(_received)}',
              style: TextStyle(
                fontSize: 11.5,
                color: p.secondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (_status != null) ...[
            const SizedBox(height: 10),
            Text(
              _status!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (!_downloading)
          TextButton(
            onPressed: () async {
              await widget.updater.skipVersion(info.version);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(tr(context, '跳过此版本')),
          ),
        TextButton(
          onPressed: _downloading ? null : () => Navigator.of(context).pop(),
          child: Text(tr(context, '稍后')),
        ),
        if (widget.isAndroid) ...[
          if (_needsInstallPermission)
            OutlinedButton(
              onPressed: () => widget.updater.openInstallUnknownAppsSettings(),
              child: Text(tr(context, '去开启权限')),
            ),
          FilledButton(
            key: const ValueKey('app-update-action-btn'),
            onPressed: _downloading ? null : _startAndroidUpdate,
            child: Text(
              tr(
                context,
                _downloading
                    ? '下载中…'
                    : _verifiedApkPath != null
                    ? '继续安装'
                    : '立即更新',
              ),
            ),
          ),
        ] else ...[
          if (info.iosMirrorUrl.isNotEmpty)
            OutlinedButton(
              onPressed: () => widget.updater.openUrl(info.iosMirrorUrl),
              child: Text(tr(context, 'GitCode 下载')),
            ),
          FilledButton(
            onPressed: () => widget.updater.openUrl(info.preferredIosUrl()),
            child: Text(tr(context, '前往下载 IPA')),
          ),
        ],
      ],
    );
  }
}
