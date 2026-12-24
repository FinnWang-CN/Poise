import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'design.dart';
import 'language.dart';

class AiFloatingButton extends StatefulWidget {
  final VoidCallback onTap;
  const AiFloatingButton({super.key, required this.onTap});

  @override
  State<AiFloatingButton> createState() => _AiFloatingButtonState();
}

class _AiFloatingButtonState extends State<AiFloatingButton> {
  static const _prefKey = 'poise.ai.fab_pos.v1';
  static const _ballSize = 46.0;
  static const _edgeMargin = 12.0;

  double? _yFraction;
  bool _dockRight = true;
  Offset? _dragOffset;
  bool _active = false;
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    _loadPosition();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  void _wake() {
    _idleTimer?.cancel();
    if (!_active && mounted) {
      setState(() => _active = true);
    }
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _active = false);
      }
    });
  }

  Future<void> _loadPosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && mounted) {
        final y = (decoded['y'] as num?)?.toDouble();
        final right = decoded['right'] as bool?;
        setState(() {
          if (y != null && y.isFinite) _yFraction = y.clamp(0.0, 1.0);
          if (right != null) _dockRight = right;
        });
      }
    } catch (_) {}
  }

  Future<void> _savePosition() async {
    if (_yFraction == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefKey,
        jsonEncode({'y': _yFraction, 'right': _dockRight}),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        const minTop = 12.0;
        final maxTop = math.max(minTop, maxH - _ballSize - 12.0);
        final maxLeft = math.max(
          _edgeMargin,
          maxW - _ballSize - _edgeMargin,
        );

        final defaultLeft = _dockRight ? maxLeft : _edgeMargin;
        final defaultTop =
            _yFraction == null
                ? (maxH - 180.0).clamp(minTop, maxTop)
                : minTop + (maxTop - minTop) * _yFraction!;
        final currentLeft = (_dragOffset?.dx ?? defaultLeft).clamp(
          _edgeMargin,
          maxLeft,
        );
        final currentTop = (_dragOffset?.dy ?? defaultTop).clamp(
          minTop,
          maxTop,
        );

        return Stack(
          children: [
            AnimatedPositioned(
              duration:
                  _dragOffset != null
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: currentLeft,
              top: currentTop,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 260),
                opacity: _active ? 1.0 : 0.84,
                child: GestureDetector(
                  onPanStart: (_) {
                    _wake();
                    setState(() {
                      _dragOffset = Offset(defaultLeft, defaultTop);
                    });
                  },
                  onPanUpdate: (details) {
                    setState(() {
                      final base =
                          _dragOffset ?? Offset(defaultLeft, defaultTop);
                      _dragOffset = Offset(
                        (base.dx + details.delta.dx).clamp(
                          _edgeMargin,
                          maxLeft,
                        ),
                        (base.dy + details.delta.dy).clamp(minTop, maxTop),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    final pos = _dragOffset;
                    if (pos == null) return;
                    final centerX = pos.dx + _ballSize / 2;
                    final span = math.max(1.0, maxTop - minTop);
                    setState(() {
                      _dockRight = centerX >= maxW / 2;
                      _yFraction = ((pos.dy - minTop) / span).clamp(0.0, 1.0);
                      _dragOffset = null;
                    });
                    _savePosition();
                    _scheduleIdle();
                  },
                  onPanCancel: () {
                    setState(() => _dragOffset = null);
                    _scheduleIdle();
                  },
                  child: Tooltip(
                    message: tr(context, 'Poise AI'),
                    child: Material(
                      key: const ValueKey('calendar-ai-fab'),
                      color: p.accentColor,
                      elevation: 4,
                      shadowColor: Colors.black.withValues(alpha: .24),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTapDown: (_) => _wake(),
                        onTapCancel: _scheduleIdle,
                        onTap: () {
                          _scheduleIdle();
                          widget.onTap();
                        },
                        child: SizedBox(
                          width: _ballSize,
                          height: _ballSize,
                          child: Icon(
                            CupertinoIcons.sparkles,
                            size: 21,
                            color: p.onAccent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
