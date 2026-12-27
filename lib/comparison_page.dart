import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'ai_chart.dart';
import 'ai_scheduler.dart';
import 'comparison.dart';
import 'design.dart';
import 'language.dart';
import 'model.dart';
import 'poise_charts.dart';

class ComparisonPage extends StatefulWidget {
  final BodyData data;
  final DateTime? initialDay;
  final AiScheduler? scheduler;

  const ComparisonPage({
    super.key,
    required this.data,
    this.initialDay,
    this.scheduler,
  });

  @override
  State<ComparisonPage> createState() => _ComparisonPageState();
}

class _ComparisonPageState extends State<ComparisonPage> {
  late final records =
      widget.data.allRecords.toList()
        ..sort((a, b) => compareMeasurements(b, a));
  final GlobalKey _exportKey = GlobalKey();
  Measurement? left, right;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final day =
        records
            .where(
              (r) =>
                  dayOf(r.time) == dayOf(widget.initialDay ?? DateTime.now()),
            )
            .toList();
    right = day.isNotEmpty ? day.first : records.firstOrNull;
    left = records.where((r) => r.id != right?.id).firstOrNull;
    if (left != null && right != null && left!.time.isAfter(right!.time)) {
      final old = left;
      left = right;
      right = old;
    }
  }

  String _slashDate(DateTime d) =>
      '${d.year}/${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';

  String time(Measurement r) =>
      r.dateOnly
          ? tr(context, '仅日期')
          : '${r.time.hour.toString().padLeft(2, '0')}:${r.time.minute.toString().padLeft(2, '0')}';

  String source(Measurement r) => tr(
    context,
    r.keepKey != null
        ? 'Keep 记录'
        : r.healthKey != null
        ? '系统记录'
        : r.note.contains('蓝牙体脂秤')
        ? '蓝牙体脂秤'
        : r.extras.isNotEmpty
        ? '文件导入'
        : '手动记录',
  );

  Future<void> _shareComparisonImage() async {
    if (_exporting || left == null || right == null) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _exportKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null || bytes.isEmpty || !mounted) return;
      final fileName =
          'poise_compare_${dateLabel(left!.time)}_vs_${dateLabel(right!.time)}.png';
      final scheduler = widget.scheduler ?? const PlatformAiScheduler();
      final res = await scheduler.shareChartImage(
        bytes,
        fileName,
        title: tr(context, '数据对比'),
      );
      if (!mounted) return;
      await presentChartShareResult(
        context: context,
        openedShareSheet: res.outcome == AiScheduleOutcome.openedSystemUi,
        unsupportedPlatform:
            res.outcome == AiScheduleOutcome.unsupportedPlatform,
        pngBytes: bytes,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(tr(context, '导出失败，请稍后重试'))),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> pick(bool baseline) async {
    if (records.isEmpty) return;
    final current = baseline ? left : right;
    final other = baseline ? right : left;
    final days = records.map((r) => dayOf(r.time)).toSet().toList()..sort();
    var day = current == null ? days.last : dayOf(current.time);
    final chosen = await showModalBottomSheet<Measurement>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (sheet) => StatefulBuilder(
            builder: (sheet, update) {
              final rows = records.where((r) => dayOf(r.time) == day).toList();
              final index = days.indexOf(day);
              return SizedBox(
                height: MediaQuery.sizeOf(sheet).height * .72,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(sheet, baseline ? '选择基准记录' : '选择对比记录'),
                              style: Theme.of(sheet).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: tr(sheet, '关闭'),
                            onPressed: () => Navigator.pop(sheet),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: tr(sheet, '上一个有记录的日期'),
                          onPressed:
                              index > 0
                                  ? () => update(() => day = days[index - 1])
                                  : null,
                          icon: const Icon(
                            CupertinoIcons.chevron_left,
                            size: 18,
                          ),
                        ),
                        Flexible(
                          child: TextButton.icon(
                            icon: const Icon(CupertinoIcons.calendar, size: 18),
                            label: Text(dateLabel(day)),
                            onPressed: () async {
                              final selected = await showDatePicker(
                                context: sheet,
                                initialDate: day,
                                firstDate: days.first,
                                lastDate: days.last,
                                selectableDayPredicate:
                                    (d) => days.contains(dayOf(d)),
                              );
                              if (selected != null && sheet.mounted) {
                                update(() => day = dayOf(selected));
                              }
                            },
                          ),
                        ),
                        IconButton(
                          tooltip: tr(sheet, '下一个有记录的日期'),
                          onPressed:
                              index < days.length - 1
                                  ? () => update(() => day = days[index + 1])
                                  : null,
                          icon: const Icon(
                            CupertinoIcons.chevron_right,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          final viewData = widget.data.forLanguage(
                            english: isEnglish(context),
                          );
                          return ListTile(
                            enabled: r.id != other?.id,
                            selected: r.id == current?.id,
                            title: Text(
                              '${time(r)} · ${viewData.displayWeight(r.kg).toStringAsFixed(2)} ${viewData.unit}',
                            ),
                            subtitle: Text(
                              r.id == other?.id
                                  ? tr(context, '已用于另一组')
                                  : source(r),
                            ),
                            trailing:
                                r.id == current?.id
                                    ? const Icon(Icons.check, size: 20)
                                    : null,
                            onTap: () => Navigator.pop(sheet, r),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
    );
    if (chosen != null && mounted) {
      setState(() {
        if (baseline) {
          left = chosen;
        } else {
          right = chosen;
        }
      });
    }
  }

  Widget _headerDateButton({
    required bool baseline,
    required Measurement? record,
    required TextAlign align,
  }) {
    final p = paletteOf(context);
    final cross =
        align == TextAlign.right
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start;
    return InkWell(
      key: ValueKey(baseline ? 'comparison-pick-left' : 'comparison-pick-right'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => pick(baseline),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          crossAxisAlignment: cross,
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment:
                  align == TextAlign.right
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
              child: Text(
                record == null ? tr(context, '选择记录') : _slashDate(record.time),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              record == null ? '—' : time(record),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: p.secondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (!_exporting) ...[
              const SizedBox(height: 2),
              Text(
                tr(context, '点击更换'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: p.accentColor,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _dateHeaderCard(int days) {
    final p = paletteOf(context);
    final pillText =
        days == 0 ? tr(context, '当天') : tr(context, '$days 天');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 4,
            child: _headerDateButton(
              baseline: true,
              record: left,
              align: TextAlign.left,
            ),
          ),
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: Container(
                    height: 1,
                    color: p.line.withValues(alpha: .8),
                  ),
                ),
                Container(
                  key: const ValueKey('comparison-day-span'),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.accentColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      pillText,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.onAccent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Container(
                    height: 1,
                    color: p.line.withValues(alpha: .8),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: _headerDateButton(
              baseline: false,
              record: right,
              align: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  Widget metricRow(ComparisonMetric m) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final english = isEnglish(context);
    final rounded =
        m.difference == null
            ? null
            : double.parse(m.difference!.toStringAsFixed(m.decimals));
    final up = rounded != null && rounded > 0;
    final down = rounded != null && rounded < 0;
    final zero = rounded != null && rounded == 0;

    final badgeColor =
        up
            ? (isDark ? const Color(0xFF818CF8) : const Color(0xFF6366F1))
            : down
            ? p.accentColor
            : (isDark ? const Color(0xFF38BDF8) : const Color(0xFF2EA8E6));
    final badgeIcon =
        up
            ? CupertinoIcons.arrow_up
            : down
            ? CupertinoIcons.arrow_down
            : CupertinoIcons.minus;

    final unitLabel =
        m.headerUnit.isEmpty
            ? ''
            : localizedUnit(m.headerUnit, english: english);
    final metricTitle =
        unitLabel.isEmpty
            ? tr(context, m.name)
            : '${tr(context, m.name)}($unitLabel)';
    final deltaValueText =
        rounded == null
            ? '—'
            : rounded.abs().toStringAsFixed(m.decimals);

    Widget sideValue(String s) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          localizedExtraValue(s, english: english)
              .replaceAll('斤', tr(context, '斤')),
          textAlign: TextAlign.center,
          maxLines: 1,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: p.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Row(
        children: [
          Expanded(flex: 3, child: sideValue(m.leftValue)),
          Expanded(
            flex: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  metricTitle,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: p.secondary,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                if (rounded == null)
                  Text(
                    '—',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: p.secondary),
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          badgeIcon,
                          size: 9,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          deltaValueText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: zero ? p.secondary : p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(flex: 3, child: sideValue(m.rightValue)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = left != null && right != null;
    final p = paletteOf(context);
    final viewData = widget.data.forLanguage(english: isEnglish(context));
    final metrics =
        ready
            ? compareRecords(viewData, left!, right!, includeDerived: true)
            : <ComparisonMetric>[];
    final anyDerived = metrics.any((m) => m.derived);
    final days =
        ready
            ? (dayOf(right!.time).difference(dayOf(left!.time)).inHours / 24)
                .round()
                .abs()
            : 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, '数据对比')),
        actions: [
          IconButton(
            tooltip: tr(context, '交换记录'),
            onPressed:
                ready
                    ? () => setState(() {
                      final a = left;
                      left = right;
                      right = a;
                    })
                    : null,
            icon: const Icon(CupertinoIcons.arrow_right_arrow_left, size: 19),
          ),
          IconButton(
            key: const ValueKey('comparison-share-btn'),
            tooltip: tr(context, '分享对比图'),
            onPressed: (!ready || _exporting) ? null : _shareComparisonImage,
            icon:
                _exporting
                    ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : const Icon(CupertinoIcons.share, size: 19),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 780),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
            children: [
              if (!ready)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    tr(context, '至少需要两条体重记录才能对比。'),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (ready) ...[
                RepaintBoundary(
                  key: _exportKey,
                  child: Container(
                    decoration: poiseCardDecoration(context, radius: 22),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        _dateHeaderCard(days),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Divider(height: 1, color: p.line),
                        ),
                        for (var i = 0; i < metrics.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Divider(
                                height: 1,
                                color: p.line.withValues(alpha: .55),
                              ),
                            ),
                          metricRow(metrics[i]),
                        ],
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Divider(height: 1, color: p.line),
                        ),
                        Builder(
                          builder: (context) {
                            final isDark =
                                Theme.of(context).brightness == Brightness.dark;
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                14,
                              ),
                              child: Row(
                                children: [
                                  PoisePosterLogo(
                                    size: 24,
                                    borderColor: p.accentColor.withValues(
                                      alpha: .35,
                                    ),
                                    dark: isDark,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Poise',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.text,
                                          ),
                                        ),
                                        Text(
                                          '${tr(context, '身体数据对比')} · poise.onepeak.cn',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: p.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  PoiseWebsiteQrBadge(
                                    size: 38,
                                    quietZone: 3.5,
                                    dark: isDark,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  tr(
                    context,
                    anyDerived
                        ? '差值 = 右侧记录 − 左侧记录。缺少明细的记录已基于体脂率与身体档案推导 17 项指标，仅供参考。'
                        : '差值 = 对比记录 − 基准记录。缺失或单位不同的指标不计算差值；增减不代表健康评价。BMI 优先使用原始值，否则按当前身高计算。',
                  ),
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.55,
                    color: p.secondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
