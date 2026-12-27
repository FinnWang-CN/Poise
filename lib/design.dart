import 'language.dart';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const accent = Color(0xFF00B578);
const canvas = Color(0xFFF3F5F7);
const ink = Color(0xFF14191F);
const muted = Color(0xFF838B95);

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  final Color background,
      surface,
      raised,
      text,
      secondary,
      line,
      sidebar,
      segment,
      accentColor,
      onAccent,
      warmAccent,
      greenAccent,
      redAccent,
      cyanAccent;
  const AppPalette({
    required this.background,
    required this.surface,
    required this.raised,
    required this.text,
    required this.secondary,
    required this.line,
    required this.sidebar,
    required this.segment,
    required this.accentColor,
    required this.onAccent,
    required this.warmAccent,
    this.greenAccent = const Color(0xFF00B578),
    this.redAccent = const Color(0xFFF04E4E),
    this.cyanAccent = const Color(0xFF2D9CDB),
  });
  static const light = AppPalette(
    background: canvas,
    surface: Colors.white,
    raised: Color(0xFFF0F2F5),
    text: ink,
    secondary: muted,
    line: Color(0xFFEAECEF),
    sidebar: Color(0xFFEBEEF2),
    segment: Color(0xFFEAECEF),
    accentColor: accent,
    onAccent: Colors.white,
    warmAccent: Color(0xFFFF7D29),
    greenAccent: Color(0xFF00B578),
    redAccent: Color(0xFFF04E4E),
    cyanAccent: Color(0xFF2D9CDB),
  );
  static const dark = AppPalette(
    background: Color(0xFF111316),
    surface: Color(0xFF1B1E23),
    raised: Color(0xFF252930),
    text: Color(0xFFF2F4F7),
    secondary: Color(0xFF8A929D),
    line: Color(0xFF2A2E35),
    sidebar: Color(0xFF15181C),
    segment: Color(0xFF22262C),
    accentColor: Color(0xFF1FD192),
    onAccent: Color(0xFF0B241A),
    warmAccent: Color(0xFFFFA052),
    greenAccent: Color(0xFF1FD192),
    redAccent: Color(0xFFFF6B6B),
    cyanAccent: Color(0xFF4DB5E8),
  );
  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? raised,
    Color? text,
    Color? secondary,
    Color? line,
    Color? sidebar,
    Color? segment,
    Color? accentColor,
    Color? onAccent,
    Color? warmAccent,
    Color? greenAccent,
    Color? redAccent,
    Color? cyanAccent,
  }) => AppPalette(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    raised: raised ?? this.raised,
    text: text ?? this.text,
    secondary: secondary ?? this.secondary,
    line: line ?? this.line,
    sidebar: sidebar ?? this.sidebar,
    segment: segment ?? this.segment,
    accentColor: accentColor ?? this.accentColor,
    onAccent: onAccent ?? this.onAccent,
    warmAccent: warmAccent ?? this.warmAccent,
    greenAccent: greenAccent ?? this.greenAccent,
    redAccent: redAccent ?? this.redAccent,
    cyanAccent: cyanAccent ?? this.cyanAccent,
  );
  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      raised: mix(raised, other.raised),
      text: mix(text, other.text),
      secondary: mix(secondary, other.secondary),
      line: mix(line, other.line),
      sidebar: mix(sidebar, other.sidebar),
      segment: mix(segment, other.segment),
      accentColor: mix(accentColor, other.accentColor),
      onAccent: mix(onAccent, other.onAccent),
      warmAccent: mix(warmAccent, other.warmAccent),
      greenAccent: mix(greenAccent, other.greenAccent),
      redAccent: mix(redAccent, other.redAccent),
      cyanAccent: mix(cyanAccent, other.cyanAccent),
    );
  }
}

BoxDecoration poiseCardDecoration(
  BuildContext context, {
  double radius = 22,
  bool tinted = false,
}) {
  final p = paletteOf(context);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: tinted ? null : p.surface,
    gradient:
        tinted
            ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors:
                  isDark
                      ? const [Color(0xFF1E2624), Color(0xFF1B1E23)]
                      : const [Color(0xFFF2FBF7), Color(0xFFFFFFFF)],
            )
            : null,
    borderRadius: BorderRadius.circular(radius),
    boxShadow:
        isDark
            ? null
            : const [
              BoxShadow(
                color: Color(0x0914191F),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
  );
}

AppPalette paletteOf(BuildContext context) =>
    Theme.of(context).extension<AppPalette>() ??
    (Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light);
SystemUiOverlayStyle appOverlay(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final p = dark ? AppPalette.dark : AppPalette.light;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    statusBarBrightness: brightness,
    systemNavigationBarColor: p.surface,
    systemNavigationBarIconBrightness:
        dark ? Brightness.light : Brightness.dark,
    systemNavigationBarDividerColor: p.line,
  );
}

ThemeData appleTheme({Brightness brightness = Brightness.light}) {
  final p = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
  final scheme =
      brightness == Brightness.dark
          ? ColorScheme.dark(
            primary: p.accentColor,
            secondary: Color(0xFF8AB0EF),
            surface: p.surface,
            onSurface: p.text,
            onPrimary: p.onAccent,
            outline: p.line,
            outlineVariant: p.line,
            surfaceContainerHighest: p.segment,
          )
          : ColorScheme.light(
            primary: p.accentColor,
            secondary: Color(0xFF4D7DD9),
            surface: p.surface,
            onSurface: p.text,
            onPrimary: p.onAccent,
            outline: p.line,
            outlineVariant: p.line,
            surfaceContainerHighest: p.segment,
          );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    platform: TargetPlatform.iOS,
    fontFamily: 'NotoSansSC',
    extensions: [p],
    cupertinoOverrideTheme: CupertinoThemeData(
      primaryColor: p.accentColor,
      brightness: brightness,
    ),
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    splashFactory: NoSplash.splashFactory,
    dividerColor: p.line,
    dividerTheme: DividerThemeData(color: p.line, thickness: .6, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      systemOverlayStyle: appOverlay(brightness),
      titleTextStyle: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: p.text,
      ),
      iconTheme: IconThemeData(color: p.accentColor, size: 22),
    ),
    cardTheme: CardTheme(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    textTheme: TextTheme(
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: p.text),
      bodySmall: TextStyle(fontSize: 12, height: 1.4, color: p.secondary),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: p.text,
      ),
      titleLarge: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        letterSpacing: -.7,
        color: p.text,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor:
          brightness == Brightness.dark
              ? const Color(0xFF252930)
              : const Color(0xFFF0F2F5),
      contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.accentColor, width: 1),
      ),
      labelStyle: TextStyle(fontSize: 13, color: p.secondary),
      hintStyle: TextStyle(
        fontSize: 14,
        color: p.secondary.withValues(
          alpha: brightness == Brightness.dark ? .55 : .65,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor:
            brightness == Brightness.dark
                ? const Color(0xFF00A870)
                : p.accentColor,
        foregroundColor: Colors.white,
        disabledBackgroundColor:
            brightness == Brightness.dark
                ? const Color(0xFF252930)
                : const Color(0xFFEAECEF),
        disabledForegroundColor: p.secondary.withValues(alpha: .65),
        elevation: 0,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'NotoSansSC',
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: .1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor:
            brightness == Brightness.dark ? Colors.white : p.accentColor,
        backgroundColor: p.surface,
        disabledForegroundColor: p.secondary.withValues(alpha: .55),
        side: BorderSide.none,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(
          fontFamily: 'NotoSansSC',
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accentColor,
        textStyle: TextStyle(
          fontFamily: 'NotoSansSC',
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
    ),
    dialogTheme: DialogTheme(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: 20,
        fontWeight: FontWeight.w600,
        color: p.text,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: p.accentColor,
      textColor: p.text,
      minLeadingWidth: 30,
      horizontalTitleGap: 14,
      titleTextStyle: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: p.text,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: 'NotoSansSC',
        fontSize: 12,
        height: 1.45,
        color: p.secondary,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStatePropertyAll(
        brightness == Brightness.dark ? Color(0xFFF1F6F4) : Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accentColor : p.segment,
      ),
      trackOutlineColor: WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.raised,
      contentTextStyle: TextStyle(color: p.text, fontFamily: 'NotoSansSC'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}

class PoiseVectorLogoPainter extends CustomPainter {
  const PoiseVectorLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 100.0;
    final sy = size.height / 100.0;
    canvas.save();
    canvas.scale(sx, sy);

    const bgRect = Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawRect(
      bgRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF22D99B), Color(0xFF00B578), Color(0xFF009664)],
          stops: [0.0, 0.52, 1.0],
        ).createShader(bgRect),
    );
    canvas.drawRect(
      bgRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.56, -0.64),
          radius: 1.24,
          colors: [
            Colors.white.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(bgRect),
    );

    final shadowPaint =
        Paint()
          ..color = const Color(0x2000593B)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2)
          ..isAntiAlias = true;

    // Layer 1: vertical stem tucked behind the folded upper arch.
    final stemRRect = RRect.fromLTRBAndCorners(
      28.0,
      27.0,
      39.6,
      82.0,
      topLeft: const Radius.circular(5.8),
      topRight: const Radius.circular(2.0),
      bottomLeft: const Radius.circular(5.8),
      bottomRight: const Radius.circular(5.8),
    );
    canvas.drawRRect(stemRRect.shift(const Offset(0, 1.8)), shadowPaint);
    canvas.drawRRect(
      stemRRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(-0.2, -0.8),
          end: Alignment(0.1, 0.2),
          colors: [Color(0xFFB5EED8), Color(0xFFEFFAF5), Color(0xFFFFFFFF)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(const Rect.fromLTRB(28.0, 27.0, 39.6, 82.0))
        ..isAntiAlias = true,
    );

    // Layer 2: upper arch & open loop ribbon.
    final ribbon =
        Path()
          ..moveTo(28.0, 41.0)
          ..lineTo(28.0, 34.0)
          ..arcToPoint(
            const Offset(43.0, 19.0),
            radius: const Radius.circular(15.0),
            clockwise: true,
          )
          ..lineTo(53.5, 19.0)
          ..arcToPoint(
            const Offset(53.5, 60.6),
            radius: const Radius.circular(20.8),
            clockwise: true,
          )
          ..lineTo(49.2, 60.6)
          ..arcToPoint(
            const Offset(49.2, 49.0),
            radius: const Radius.circular(5.8),
            clockwise: true,
          )
          ..lineTo(53.5, 49.0)
          ..arcToPoint(
            const Offset(53.5, 30.6),
            radius: const Radius.circular(9.2),
            clockwise: false,
          )
          ..lineTo(39.6, 30.6)
          ..quadraticBezierTo(28.0, 30.6, 28.0, 41.0)
          ..close();

    canvas.drawPath(ribbon.shift(const Offset(0, 1.8)), shadowPaint);
    canvas.drawPath(
      ribbon,
      Paint()
        ..color = Colors.white
        ..isAntiAlias = true,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PoiseVectorLogoPainter oldDelegate) => false;
}

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 30});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .26),
    child: SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(painter: PoiseVectorLogoPainter()),
    ),
  );
}

class AppleSegments<T extends Object> extends StatelessWidget {
  final T? value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  const AppleSegments({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        backgroundColor: p.segment,
        thumbColor: isDark ? const Color(0xFF2C313A) : Colors.white,
        padding: EdgeInsets.all(2.5),
        children: items.map(
          (key, label) => MapEntry(
            key,
            Padding(
              padding: EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tr(context, label),
                  style: TextStyle(
                    fontFamily: 'NotoSansSC',
                    fontSize: 13,
                    fontWeight:
                        key == value ? FontWeight.w600 : FontWeight.w400,
                    color: key == value ? p.text : p.secondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        onValueChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

class FrostedTabs extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onChanged;
  final bool showAiTab;
  final bool showFoodTab;
  const FrostedTabs({
    super.key,
    required this.selected,
    required this.onChanged,
    this.showAiTab = false,
    this.showFoodTab = false,
  });
  static const labels = ['今日', '趋势', '设置'];
  static const icons = [
    CupertinoIcons.heart,
    CupertinoIcons.chart_bar,
    CupertinoIcons.gear_alt,
  ];
  static const labelsWithAi = ['今日', '趋势', 'AI', '设置'];
  static const iconsWithAi = [
    CupertinoIcons.heart,
    CupertinoIcons.chart_bar,
    CupertinoIcons.sparkles,
    CupertinoIcons.gear_alt,
  ];
  static List<String> labelsFor({
    required bool showAiTab,
    bool showFoodTab = false,
  }) => [
    '今日',
    if (showFoodTab) '饮食',
    '趋势',
    if (showAiTab) 'AI',
    '设置',
  ];
  static List<IconData> iconsFor({
    required bool showAiTab,
    bool showFoodTab = false,
  }) => [
    CupertinoIcons.heart,
    if (showFoodTab) Icons.restaurant_outlined,
    CupertinoIcons.chart_bar,
    if (showAiTab) CupertinoIcons.sparkles,
    CupertinoIcons.gear_alt,
  ];
  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tabLabels = labelsFor(
      showAiTab: showAiTab,
      showFoodTab: showFoodTab,
    );
    final tabIcons = iconsFor(
      showAiTab: showAiTab,
      showFoodTab: showFoodTab,
    );
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface.withValues(alpha: isDark ? .94 : .96),
            border: Border(
              top: BorderSide(
                color: p.line.withValues(alpha: isDark ? .6 : .9),
                width: .5,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 60,
              child: Row(
                children: List.generate(
                  tabLabels.length,
                  (i) => Expanded(
                    child: Semantics(
                      selected: selected == i,
                      button: true,
                      child: InkWell(
                        key: ValueKey('nav-tab-${tabLabels[i]}'),
                        onTap: () => onChanged(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              tabIcons[i],
                              size: 22,
                              applyTextScaling: false,
                              color:
                                  selected == i ? p.accentColor : p.secondary,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              tr(context, tabLabels[i]),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight:
                                    selected == i
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                color:
                                    selected == i ? p.accentColor : p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget sectionHeading(
  String title,
  String subtitle, {
  bool compact = true,
  Widget? trailing,
}) => _SectionHeading(
  title,
  subtitle,
  compact: compact,
  trailing: trailing,
);

class _SectionHeading extends StatelessWidget {
  final String title, subtitle;
  final bool compact;
  final Widget? trailing;
  const _SectionHeading(
    this.title,
    this.subtitle, {
    this.compact = false,
    this.trailing,
  });
  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final titleWidget = Text(
      tr(context, title),
      style: TextStyle(
        fontSize: compact ? 25 : 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        color: p.text,
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 14 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (trailing != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: titleWidget,
                  ),
                ),
                const SizedBox(width: 8),
                trailing!,
              ],
            )
          else
            titleWidget,
          SizedBox(height: 5),
          Text(
            tr(context, subtitle),
            style: TextStyle(fontSize: 13, color: p.secondary),
          ),
        ],
      ),
    );
  }
}

Widget settingIcon(IconData icon, Color color) => Container(
  width: 34,
  height: 34,
  decoration: BoxDecoration(
    color: color.withValues(alpha: .13),
    borderRadius: BorderRadius.circular(9),
  ),
  child: Icon(icon, color: color, size: 20),
);

/// Shared 34x34 circular header action icon matching the Today tab aesthetic.
class PoiseRoundHeaderIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  const PoiseRoundHeaderIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: p.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 17,
              color:
                  onPressed == null
                      ? p.secondary.withValues(alpha: .45)
                      : (color ?? p.text),
            ),
          ),
        ),
      ),
    );
  }
}
