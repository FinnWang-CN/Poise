import 'dart:convert';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'design.dart';
import 'language.dart';
import 'meal_photo_stub.dart' if (dart.library.io) 'meal_photo_io.dart';
import 'nutrition_core.dart';
import 'photo_compress.dart';

const _appChannel = MethodChannel('com.qingheng.bodylog/app');
const _prefsPrefix = 'poise.meal_photo.';
const _prefsIndexKey = 'poise.meal_photo.index.v1';
const _maxWebStoredPhotos = 40;
final _validPhotoId = RegExp(r'^[a-zA-Z0-9._-]+$');

class MealPhotoStore {
  MealPhotoStore._();
  static final MealPhotoStore instance = MealPhotoStore._();

  final Map<String, Uint8List> _cache = {};
  bool _dirChecked = false;
  String? _docsDir;

  @visibleForTesting
  void resetForTest() {
    _cache.clear();
    _dirChecked = false;
    _docsDir = null;
  }

  Future<String?> _resolveDocsDir() async {
    if (kIsWeb) return null;
    if (_dirChecked) return _docsDir;
    _dirChecked = true;
    try {
      final path = await _appChannel
          .invokeMethod<String>('getDocumentsDir')
          .timeout(const Duration(milliseconds: 250));
      final trimmed = path?.trim();
      if (trimmed != null && trimmed.isNotEmpty) {
        _docsDir = trimmed;
      }
    } on MissingPluginException {
      _docsDir = null;
    } catch (_) {
      _docsDir = null;
    }
    return _docsDir;
  }

  bool _isValidId(String? photoId) =>
      photoId != null &&
      photoId.isNotEmpty &&
      photoId.length <= 120 &&
      _validPhotoId.hasMatch(photoId);

  Uint8List? peekCached(String? photoId) {
    if (!_isValidId(photoId)) return null;
    return _cache[photoId!];
  }

  Future<String?> savePhoto(Uint8List rawBytes) async {
    if (rawBytes.isEmpty) return null;
    final stored = await prepareMealPhotoForStorage(
      rawBytes,
      compactForWeb: kIsWeb,
    );
    final id =
        'mp-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}.img';

    final docsDir = await _resolveDocsDir();
    if (docsDir != null) {
      final ok = await writeMealPhotoFile(docsDir, id, stored);
      if (ok) {
        _cache[id] = stored;
        return id;
      }
    }

    // Web or environments without native documents directory (e.g. widget tests).
    try {
      final prefs = await SharedPreferences.getInstance();
      final index = _readIndex(prefs);
      index.remove(id);
      index.add(id);
      while (index.length > _maxWebStoredPhotos) {
        final oldest = index.removeAt(0);
        _cache.remove(oldest);
        await prefs.remove('$_prefsPrefix$oldest');
      }
      final saved = await prefs.setString(
        '$_prefsPrefix$id',
        base64Encode(stored),
      );
      if (!saved) return null;
      await prefs.setString(_prefsIndexKey, jsonEncode(index));
      _cache[id] = stored;
      return id;
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> savePhotos(Iterable<Uint8List> rawList) async {
    final saved = <String>[];
    for (final raw in rawList) {
      if (raw.isEmpty) continue;
      final id = await savePhoto(raw);
      if (id != null && id.isNotEmpty) {
        saved.add(id);
      }
    }
    return saved;
  }

  Future<Uint8List?> loadPhoto(String? photoId) async {
    if (!_isValidId(photoId)) return null;
    final id = photoId!;
    final cached = _cache[id];
    if (cached != null) return cached;

    final docsDir = await _resolveDocsDir();
    if (docsDir != null) {
      final fromFile = await readMealPhotoFile(docsDir, id);
      if (fromFile != null) {
        _cache[id] = fromFile;
        return fromFile;
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString('$_prefsPrefix$id');
      if (encoded != null && encoded.isNotEmpty) {
        final decoded = base64Decode(encoded);
        if (decoded.isNotEmpty) {
          _cache[id] = decoded;
          return decoded;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> deletePhotos(Iterable<String> photoIds) async {
    final targets = photoIds.where(_isValidId).toSet();
    if (targets.isEmpty) return;
    for (final id in targets) {
      _cache.remove(id);
    }

    final docsDir = await _resolveDocsDir();
    if (docsDir != null) {
      for (final id in targets) {
        await deleteMealPhotoFile(docsDir, id);
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final index = _readIndex(prefs);
      var changed = false;
      for (final id in targets) {
        await prefs.remove('$_prefsPrefix$id');
        if (index.remove(id)) changed = true;
      }
      if (changed) {
        await prefs.setString(_prefsIndexKey, jsonEncode(index));
      }
    } catch (_) {}
  }

  List<String> _readIndex(SharedPreferences prefs) {
    final raw = prefs.getString(_prefsIndexKey);
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().where(_isValidId).toList();
      }
    } catch (_) {}
    return <String>[];
  }
}

Set<String> collectReferencedMealPhotoIds(FoodData data) {
  final ids = <String>{};
  for (final day in data.days.values) {
    for (final entry in day.entries) {
      for (final id in entry.photoIds) {
        if (id.isNotEmpty) ids.add(id);
      }
    }
  }
  return ids;
}

class MealPhotoThumb extends StatefulWidget {
  final String photoId;
  final double size;
  final double radius;
  final int badgeCount;
  final VoidCallback? onTap;

  const MealPhotoThumb({
    super.key,
    required this.photoId,
    this.size = 46,
    this.radius = 10,
    this.badgeCount = 1,
    this.onTap,
  });

  @override
  State<MealPhotoThumb> createState() => _MealPhotoThumbState();
}

class _MealPhotoThumbState extends State<MealPhotoThumb> {
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    _syncFuture();
  }

  @override
  void didUpdateWidget(covariant MealPhotoThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoId != widget.photoId) {
      _syncFuture();
    }
  }

  void _syncFuture() {
    final cached = MealPhotoStore.instance.peekCached(widget.photoId);
    _future =
        cached != null ? null : MealPhotoStore.instance.loadPhoto(widget.photoId);
  }

  Widget _placeholder(AppPalette p) => Container(
    width: widget.size,
    height: widget.size,
    decoration: BoxDecoration(
      color: p.raised,
      borderRadius: BorderRadius.circular(widget.radius),
      border: Border.all(color: p.line, width: .6),
    ),
    child: Icon(
      CupertinoIcons.photo,
      size: widget.size * 0.42,
      color: p.secondary.withValues(alpha: .7),
    ),
  );

  Widget _imageBox(AppPalette p, Uint8List bytes) => Container(
    width: widget.size,
    height: widget.size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(widget.radius),
      border: Border.all(color: p.line, width: .6),
    ),
    clipBehavior: Clip.antiAlias,
    child: Image.memory(
      bytes,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _placeholder(p),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final cached = MealPhotoStore.instance.peekCached(widget.photoId);
    final rawContent =
        cached != null
            ? _imageBox(p, cached)
            : FutureBuilder<Uint8List?>(
              future: _future,
              builder: (context, snap) {
                final bytes = snap.data;
                if (bytes == null || bytes.isEmpty) {
                  return _placeholder(p);
                }
                return _imageBox(p, bytes);
              },
            );
    final content =
        widget.badgeCount > 1
            ? Stack(
              children: [
                rawContent,
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    key: ValueKey('meal-photo-badge-${widget.photoId}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4.5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: .68),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${widget.badgeCount}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            )
            : rawContent;

    if (widget.onTap == null) {
      return SizedBox(
        key: ValueKey('meal-photo-thumb-${widget.photoId}'),
        width: widget.size,
        height: widget.size,
        child: content,
      );
    }

    return Semantics(
      button: true,
      label: tr(context, '查看餐食照片'),
      child: InkWell(
        key: ValueKey('meal-photo-thumb-${widget.photoId}'),
        borderRadius: BorderRadius.circular(widget.radius),
        onTap: widget.onTap,
        child: content,
      ),
    );
  }
}

Future<void> showMealPhotoViewer(
  BuildContext context, {
  String? photoId,
  List<String>? photoIds,
  int initialIndex = 0,
  String? title,
}) async {
  final ids = <String>[
    if (photoIds != null)
      for (final id in photoIds)
        if (id.trim().isNotEmpty) id.trim(),
    if ((photoIds == null || photoIds.isEmpty) &&
        photoId != null &&
        photoId.trim().isNotEmpty)
      photoId.trim(),
  ];
  if (ids.isEmpty) return;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .88),
    builder: (dialogContext) => _MealPhotoViewerDialog(
      photoIds: ids,
      initialIndex: initialIndex.clamp(0, ids.length - 1),
      title: title,
    ),
  );
}

Future<void> showMemoryPhotoViewer(
  BuildContext context, {
  required List<Uint8List> images,
  int initialIndex = 0,
  String? title,
}) async {
  if (images.isEmpty) return;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .88),
    builder: (dialogContext) => _MealPhotoViewerDialog(
      memoryImages: images,
      initialIndex: initialIndex.clamp(0, images.length - 1),
      title: title,
    ),
  );
}

class _MealPhotoViewerDialog extends StatefulWidget {
  final List<String> photoIds;
  final List<Uint8List> memoryImages;
  final int initialIndex;
  final String? title;

  const _MealPhotoViewerDialog({
    this.photoIds = const [],
    this.memoryImages = const [],
    this.initialIndex = 0,
    this.title,
  });

  @override
  State<_MealPhotoViewerDialog> createState() => _MealPhotoViewerDialogState();
}

class _MealPhotoViewerDialogState extends State<_MealPhotoViewerDialog> {
  late final PageController _pageController = PageController(
    initialPage: widget.initialIndex,
  );
  late int _currentIndex = widget.initialIndex;
  final Map<String, Future<Uint8List?>> _futures = {};

  int get _count =>
      widget.memoryImages.isNotEmpty
          ? widget.memoryImages.length
          : widget.photoIds.length;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<Uint8List?> _futureFor(String id) =>
      _futures.putIfAbsent(id, () => MealPhotoStore.instance.loadPhoto(id));

  Widget _buildPage(int index) {
    if (widget.memoryImages.isNotEmpty) {
      return Center(child: _viewerImage(widget.memoryImages[index]));
    }
    final id = widget.photoIds[index];
    final cached = MealPhotoStore.instance.peekCached(id);
    if (cached != null) {
      return Center(child: _viewerImage(cached));
    }
    return Center(
      child: FutureBuilder<Uint8List?>(
        future: _futureFor(id),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const CircularProgressIndicator(color: Colors.white70);
          }
          final bytes = snap.data;
          if (bytes == null || bytes.isEmpty) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  CupertinoIcons.photo,
                  size: 42,
                  color: Colors.white54,
                ),
                const SizedBox(height: 10),
                Text(
                  tr(context, '照片未找到或已清理'),
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            );
          }
          return _viewerImage(bytes);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child:
                  _count <= 1
                      ? _buildPage(0)
                      : PageView.builder(
                        controller: _pageController,
                        itemCount: _count,
                        onPageChanged: (i) => setState(() => _currentIndex = i),
                        itemBuilder: (_, index) => _buildPage(index),
                      ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child:
                        (widget.title != null &&
                                widget.title!.trim().isNotEmpty)
                            ? Text(
                              widget.title!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                            : const SizedBox.shrink(),
                  ),
                  if (_count > 1) ...[
                    Container(
                      key: const ValueKey('meal-photo-viewer-counter'),
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .52),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_currentIndex + 1} / $_count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('meal-photo-viewer-close'),
                    tooltip: tr(context, '关闭'),
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: .48),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(CupertinoIcons.xmark, size: 19),
                  ),
                ],
              ),
            ),
          ),
          if (_count > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        tooltip: tr(context, '上一张'),
                        onPressed:
                            _currentIndex > 0
                                ? () => _pageController.previousPage(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                )
                                : null,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: .45),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white30,
                        ),
                        icon: const Icon(CupertinoIcons.chevron_left, size: 18),
                      ),
                      const SizedBox(width: 12),
                      for (var i = 0; i < _count; i++)
                        Container(
                          width: i == _currentIndex ? 16 : 6,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color:
                                i == _currentIndex
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: .4),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      const SizedBox(width: 12),
                      IconButton(
                        tooltip: tr(context, '下一张'),
                        onPressed:
                            _currentIndex < _count - 1
                                ? () => _pageController.nextPage(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                )
                                : null,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withValues(alpha: .45),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white30,
                        ),
                        icon: const Icon(
                          CupertinoIcons.chevron_right,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _viewerImage(Uint8List bytes) => GestureDetector(
    onTap: () {},
    child: InteractiveViewer(
      minScale: 1,
      maxScale: 4,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 900),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
        ),
      ),
    ),
  );
}
