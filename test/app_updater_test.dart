import 'dart:convert';
import 'dart:io';

import 'package:bodylog/app_updater.dart';
import 'package:bodylog/design.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('compareSemVer and normalizeVersion handle tags and build numbers', () {
    expect(normalizeVersion('v0.9.16+45'), '0.9.16');
    expect(normalizeVersion('V1.2.0-beta'), '1.2.0');
    expect(compareSemVer('v0.9.16', '0.9.15'), greaterThan(0));
    expect(compareSemVer('0.10.0', '0.9.99'), greaterThan(0));
    expect(compareSemVer('0.9.15+44', '0.9.15'), 0);
    expect(compareSemVer('0.9.14', '0.9.15'), lessThan(0));
  });

  test('isAllowedUpdateUrl allows only official HTTPS hosts', () {
    expect(
      isAllowedUpdateUrl(
        'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise.apk',
      ),
      isTrue,
    );
    expect(
      isAllowedUpdateUrl(
        'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.16/poise.apk',
      ),
      isTrue,
    );
    expect(
      isAllowedUpdateUrl(
        'http://github.com/FinnWang-CN/Poise/releases/latest',
      ),
      isFalse,
    );
    expect(isAllowedUpdateUrl('https://evil.example.com/poise.apk'), isFalse);
  });

  test('resolveAndroidApk and preferredIosUrl pick GitCode for zh and GitHub for en', () {
    final info = AppReleaseInfo.fromReleaseJson({
      'version': '0.9.16',
      'size': '32.1 MB',
      'sha256':
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      'github':
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise-0.9.16-arm64-v8a.apk',
      'mirror':
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.16/poise-0.9.16-arm64-v8a.apk',
      'iosGithub':
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise-0.9.16-unsigned.ipa',
      'iosMirror':
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.16/poise-0.9.16-unsigned.ipa',
      'sizeV7': '29.8 MB',
      'sha256V7':
          'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      'githubV7':
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise-0.9.16-armeabi-v7a.apk',
      'mirrorV7':
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.16/poise-0.9.16-armeabi-v7a.apk',
    }, source: 'GitCode')!;

    final arm64Zh = info.resolveAndroidApk(
      ['arm64-v8a', 'armeabi-v7a'],
      preferGitCode: true,
    );
    expect(arm64Zh.fileName, 'poise-0.9.16-arm64-v8a.apk');
    expect(arm64Zh.urls.first, contains('gitcode.com'));
    expect(arm64Zh.urls.last, contains('github.com'));
    expect(info.preferredIosUrl(preferGitCode: true), contains('gitcode.com'));

    final arm64En = info.resolveAndroidApk(
      ['arm64-v8a', 'armeabi-v7a'],
      preferGitCode: false,
    );
    expect(arm64En.urls.first, contains('github.com'));
    expect(arm64En.urls.last, contains('gitcode.com'));
    expect(info.preferredIosUrl(preferGitCode: false), contains('github.com'));

    final v7 = info.resolveAndroidApk(['armeabi-v7a'], preferGitCode: true);
    expect(v7.fileName, 'poise-0.9.16-armeabi-v7a.apk');
    expect(v7.size, '29.8 MB');
    expect(v7.urls.first, contains('armeabi-v7a.apk'));
  });

  test('checkForUpdate picks highest version across raw manifests, falls back to API, respects throttle & skip', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient((req) async {
      final url = req.url.toString();
      if (url.contains('raw.gitcode.com')) {
        return http.Response(
          jsonEncode({'version': '0.9.15', 'github': 'https://github.com/a/b.apk'}),
          200,
        );
      }
      if (url.contains('raw.githubusercontent.com')) {
        return http.Response(
          jsonEncode({
            'version': '0.9.16',
            'notes': '- 多图记餐\n- 运动与步数',
            'size': '32.0 MB',
            'github': 'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise.apk',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('not found', 404);
    });
    final updater = AppUpdater(client: client);
    addTearDown(updater.dispose);

    final t0 = DateTime(2026, 12, 25, 12, 0);
    final first = await updater.checkForUpdate(currentVersion: '0.9.15', now: t0);
    expect(first.hasUpdate, isTrue);
    expect(first.latest?.version, '0.9.16');
    expect(first.latest?.source, 'GitHub');
    expect(first.skipped, isFalse);

    // Throttled within 24h for automatic checks.
    final throttled = await updater.checkForUpdate(
      currentVersion: '0.9.15',
      now: t0.add(const Duration(hours: 2)),
    );
    expect(throttled.latest, isNull);

    // Skipping marks automatic check as skipped, but manual check still surfaces it.
    await updater.skipVersion('0.9.16');
    final skipped = await updater.checkForUpdate(
      currentVersion: '0.9.15',
      now: t0.add(const Duration(hours: 30)),
    );
    expect(skipped.hasUpdate, isTrue);
    expect(skipped.skipped, isTrue);

    final manual = await updater.checkForUpdate(
      currentVersion: '0.9.15',
      manual: true,
      now: t0.add(const Duration(hours: 31)),
    );
    expect(manual.hasUpdate, isTrue);
    expect(manual.skipped, isFalse);

    // API fallback when raw manifests fail.
    final fallbackClient = MockClient((req) async {
      if (req.url.toString().contains('raw.')) {
        return http.Response('error', 503);
      }
      if (req.url.toString().contains('api.gitcode.com')) {
        return http.Response(
          jsonEncode({
            'tag_name': 'v0.9.17',
            'body': '### 更新内容 / What\'s Changed\n- 自动更新\n\n### Android 安装包 (APK)\n- SHA-256: `${'c' * 64}`',
            'assets': [
              {
                'name': 'poise-0.9.17-arm64-v8a.apk',
                'size': 33554432,
                'browser_download_url':
                    'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.17/poise-0.9.17-arm64-v8a.apk',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('error', 500);
    });
    final fallbackUpdater = AppUpdater(client: fallbackClient);
    addTearDown(fallbackUpdater.dispose);
    final apiRes = await fallbackUpdater.checkForUpdate(
      currentVersion: '0.9.16',
      manual: true,
    );
    expect(apiRes.hasUpdate, isTrue);
    expect(apiRes.latest?.version, '0.9.17');
    expect(apiRes.latest?.apkSha256, 'c' * 64);
    expect(apiRes.latest?.apkMirrorUrl, contains('gitcode.com'));

    // When both sources have the same version, zh prefers GitCode and en prefers GitHub.
    final sameVersionClient = MockClient((req) async {
      return http.Response(
        jsonEncode({
          'version': '0.9.17',
          'github': 'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.17/poise.apk',
          'mirror': 'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.17/poise.apk',
        }),
        200,
      );
    });
    final sameUpdater = AppUpdater(client: sameVersionClient);
    addTearDown(sameUpdater.dispose);
    final zhSame = await sameUpdater.checkForUpdate(
      currentVersion: '0.9.16',
      manual: true,
      preferGitCode: true,
    );
    final enSame = await sameUpdater.checkForUpdate(
      currentVersion: '0.9.16',
      manual: true,
      preferGitCode: false,
    );
    expect(zhSame.latest?.source, 'GitCode');
    expect(enSame.latest?.source, 'GitHub');
  });

  test('downloadVerifiedApk falls back to GitHub and rejects SHA-256 mismatch', () async {
    final tmpDir = await Directory.systemTemp.createTemp('poise_updater_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    const channel = MethodChannel('com.qingheng.bodylog/app');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getCacheDir') return tmpDir.path;
          if (call.method == 'getSupportedAbis') return ['arm64-v8a'];
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final goodBytes = utf8.encode('fake-apk-payload');
    final goodSha = sha256.convert(goodBytes).toString();
    final info = AppReleaseInfo(
      version: '0.9.16',
      apkSha256: goodSha,
      apkMirrorUrl:
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.16/poise-0.9.16-arm64-v8a.apk',
      apkUrl:
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.16/poise-0.9.16-arm64-v8a.apk',
    );

    final fallbackClient = MockClient((req) async {
      if (req.url.host.contains('gitcode.com')) {
        return http.Response('mirror down', 503);
      }
      return http.Response.bytes(goodBytes, 200);
    });
    final updater = AppUpdater(client: fallbackClient);
    addTearDown(updater.dispose);

    final ok = await updater.downloadVerifiedApk(
      info: info,
      onProgress: (_, __, ___) {},
    );
    expect(ok.usedUrl, contains('github.com'));
    expect(ok.sha256, goodSha);
    expect(await File(ok.path).exists(), isTrue);

    final badClient = MockClient(
      (_) async => http.Response.bytes(utf8.encode('tampered'), 200),
    );
    final badUpdater = AppUpdater(client: badClient);
    addTearDown(badUpdater.dispose);
    await expectLater(
      badUpdater.downloadVerifiedApk(info: info, onProgress: (_, __, ___) {}),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('SHA-256'),
        ),
      ),
    );
  });

  testWidgets('showAppUpdateDialog uses real OS platform under appleTheme() and renders horizontal secondary row', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final info = AppReleaseInfo(
      version: '0.9.17',
      notes: '- 校准蓝牙体脂算法\n- 升级 17 项身体数据对比',
      source: 'GitCode',
      apkSize: '32.4 MB',
      iosSize: '21.9 MB',
      apkUrl:
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.17/poise-0.9.17-arm64-v8a.apk',
      apkMirrorUrl:
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.17/poise-0.9.17-arm64-v8a.apk',
      iosUrl:
          'https://github.com/FinnWang-CN/Poise/releases/download/v0.9.17/poise-0.9.17-unsigned.ipa',
      iosMirrorUrl:
          'https://gitcode.com/FinnWang/Poise/releases/download/v0.9.17/poise-0.9.17-unsigned.ipa',
    );
    final updater = AppUpdater(
      client: MockClient((_) async => http.Response('', 404)),
    );
    addTearDown(updater.dispose);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    // 1) Android with unmodified appleTheme() (whose ThemeData.platform is iOS!)
    // must show Android APK update, 32.4 MB, GitCode badge, and horizontal skip/later row.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: appleTheme(),
        locale: const Locale('zh'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder:
                (ctx) => TextButton(
                  onPressed:
                      () => showAppUpdateDialog(
                        ctx,
                        currentVersion: '0.9.16',
                        info: info,
                        updater: updater,
                      ),
                  child: const Text('open'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 v0.9.17'), findsOneWidget);
    expect(find.text('32.4 MB'), findsOneWidget);
    expect(find.text('GitCode'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('前往下载 IPA'), findsNothing);
    expect(find.textContaining('Sideloadly'), findsNothing);

    // Secondary buttons (跳过此版本 / 稍后) must sit side-by-side on the same horizontal row.
    final skipRect = tester.getRect(find.byKey(const ValueKey('app-update-skip-btn')));
    final laterRect = tester.getRect(find.byKey(const ValueKey('app-update-later-btn')));
    expect((skipRect.center.dy - laterRect.center.dy).abs(), lessThan(2.0));
    expect(skipRect.right, lessThanOrEqualTo(laterRect.left));

    await tester.tap(find.byKey(const ValueKey('app-update-skip-btn')));
    await tester.pumpAndSettle();
    expect(await updater.getSkippedVersion(), '0.9.17');

    // 2) English iOS variant defaults to GitHub badge and has zero Chinese characters on 320px @ 1.3x.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.binding.setSurfaceSize(const Size(320, 640));
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('ios-updater-app'),
        theme: appleTheme(),
        locale: const Locale('en'),
        supportedLocales: const [Locale('zh'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
              ),
              child: child!,
            ),
        home: Scaffold(
          body: Builder(
            builder:
                (ctx) => TextButton(
                  onPressed:
                      () => showAppUpdateDialog(
                        ctx,
                        currentVersion: '0.9.16',
                        info: AppReleaseInfo(
                          version: '0.9.17',
                          notes: '- Calibrate BIA model',
                          source: 'GitCode',
                          iosSize: '21.9 MB',
                          iosUrl: info.iosUrl,
                          iosMirrorUrl: info.iosMirrorUrl,
                        ),
                        updater: updater,
                      ),
                  child: const Text('open-ios'),
                ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-ios'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Update available: v0.9.17'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('Download IPA'), findsOneWidget);
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((w) => w.data ?? '')
        .join('\n');
    expect(RegExp(r'[\u4e00-\u9fff]').hasMatch(texts), isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
