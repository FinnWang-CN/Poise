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
  static const _pillHeight = 40.0;
  static const _dragWidthEstimate = 104.0;
  static const _edgeMargin = 14.0;

  double _yFraction = 0.92;
  bool _dockRight = true;
  Offset? _dragOffset;

  @override
  void initState() {
    super.initState();
    _loadPosition();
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
        final minTop = 76.0;
        final maxTop = math.max(minTop, maxH - 172.0);
        final maxLeft = math.max(
          _edgeMargin,
          maxW - _dragWidthEstimate - _edgeMargin,
        );
        final defaultTop = minTop + (maxTop - minTop) * _yFraction;

        final pill = Material(
          key: const ValueKey('calendar-ai-fab'),
          color: p.accentColor,
          elevation: 4,
          shadowColor: Colors.black.withValues(alpha: .22),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: widget.onTap,
            child: SizedBox(
              height: _pillHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.sparkles,
                      size: 16,
                      color: p.onAccent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      tr(context, 'AI 助手'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.onAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final draggable = GestureDetector(
          onPanStart: (_) {
            setState(() {
              _dragOffset = Offset(
                _dockRight ? maxLeft : _edgeMargin,
                defaultTop,
              );
            });
          },
          onPanUpdate: (details) {
            setState(() {
              final base =
                  _dragOffset ??
                  Offset(_dockRight ? maxLeft : _edgeMargin, defaultTop);
              _dragOffset = Offset(
                (base.dx + details.delta.dx).clamp(_edgeMargin, maxLeft),
                (base.dy + details.delta.dy).clamp(minTop, maxTop),
              );
            });
          },
          onPanEnd: (_) {
            final pos = _dragOffset;
            if (pos == null) return;
            final centerX = pos.dx + _dragWidthEstimate / 2;
            final span = math.max(1.0, maxTop - minTop);
            setState(() {
              _dockRight = centerX >= maxW / 2;
              _yFraction = ((pos.dy - minTop) / span).clamp(0.0, 1.0);
              _dragOffset = null;
            });
            _savePosition();
          },
          child: pill,
        );

        return Stack(
          children: [
            if (_dragOffset != null)
              Positioned(
                left: _dragOffset!.dx.clamp(_edgeMargin, maxLeft),
                top: _dragOffset!.dy.clamp(minTop, maxTop),
                child: draggable,
              )
            else
              Positioned(
                left: _dockRight ? null : _edgeMargin,
                right: _dockRight ? _edgeMargin : null,
                top: defaultTop.clamp(minTop, maxTop),
                child: draggable,
              ),
          ],
        );
      },
    );
  }
}
