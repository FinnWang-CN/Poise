import 'language.dart';
import 'dart:math';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'design.dart';
import 'model.dart';

/// A stable-height record slot remains pinned above the main navigation.
class DailyRecordsPane extends StatefulWidget {
  final DateTime day;
  final Period period;
  final List<Measurement> records;
  final String unit;
  final double maxHeight;
  final Widget Function(Measurement) recordBuilder;
  final double Function(double) measureRecord;
  final VoidCallback? onAddWeight;
  final VoidCallback? onAddFood;
  const DailyRecordsPane({
    super.key,
    required this.day,
    required this.period,
    required this.records,
    required this.unit,
    required this.maxHeight,
    required this.recordBuilder,
    required this.measureRecord,
    this.onAddWeight,
    this.onAddFood,
  });
  @override
  State<DailyRecordsPane> createState() => _DailyRecordsPaneState();
}

class _DailyRecordsPaneState extends State<DailyRecordsPane> {
  final controller = PageController(keepPage: false);
  int index = 0;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = widget.records.length;
      final current = count == 0 ? 0 : min(index, count - 1);
      double textHeight(String text, double fontSize) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium!.copyWith(fontSize: fontSize),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        return painter.height;
      }

      final headerHeight = max(textHeight('日期', 13), textHeight('1 / 5', 11));
      // Reserve the same card slot even on days without records.
      final contentHeight = widget.measureRecord(max(1, box.maxWidth - 40));
      final height = min(
        widget.maxHeight,
        10 + headerHeight + 8 + contentHeight,
      );
      return SizedBox(
        key: ValueKey('day-records'),
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: paletteOf(context).background,
            border: Border(
              top: BorderSide(color: paletteOf(context).line, width: .6),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr(
                            context,
                            '${dateLabel(widget.day)} · ${widget.period.label}',
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 8),
                    if (count > 0 &&
                        (widget.onAddWeight != null ||
                            widget.onAddFood != null)) ...[
                      if (widget.onAddWeight != null)
                        _compactHeaderIcon(
                          context,
                          key: const ValueKey('month-day-add-weight'),
                          icon: CupertinoIcons.add,
                          tooltip: tr(context, '记体重'),
                          color: paletteOf(context).accentColor,
                          onTap: widget.onAddWeight!,
                        ),
                      if (widget.onAddWeight != null &&
                          widget.onAddFood != null)
                        const SizedBox(width: 6),
                      if (widget.onAddFood != null)
                        _compactHeaderIcon(
                          context,
                          key: const ValueKey('month-day-add-food'),
                          icon: Icons.restaurant_outlined,
                          tooltip: tr(context, '记饮食'),
                          color: paletteOf(context).warmAccent,
                          onTap: widget.onAddFood!,
                        ),
                      const SizedBox(width: 8),
                    ],
                    Semantics(
                      excludeSemantics: true,
                      label:
                          count > 1
                              ? tr(
                                context,
                                '第 ${current + 1} 条，共 $count 条。左右滑动切换。',
                              )
                              : tr(context, '$count 次记录，${widget.unit}'),
                      onIncrease:
                          count > 1 && current < count - 1
                              ? () => controller.nextPage(
                                duration: Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                              )
                              : null,
                      onDecrease:
                          count > 1 && current > 0
                              ? () => controller.previousPage(
                                duration: Duration(milliseconds: 220),
                                curve: Curves.easeOut,
                              )
                              : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (count > 1) ...[
                            Icon(
                              CupertinoIcons.arrow_left_right,
                              size: 12,
                              color: paletteOf(context).secondary,
                            ),
                            SizedBox(width: 5),
                          ],
                          Text(
                            tr(
                              context,
                              count > 1
                                  ? '${current + 1} / $count · ${widget.unit}'
                                  : '$count 次记录 · ${widget.unit}',
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              color: paletteOf(context).secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Expanded(
                  child:
                      count == 0
                          ? SingleChildScrollView(
                            primary: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tr(context, '这一天还没有记录'),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (widget.onAddWeight != null ||
                                    widget.onAddFood != null)
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      if (widget.onAddWeight != null)
                                        FilledButton.tonalIcon(
                                          key: const ValueKey(
                                            'month-day-add-weight',
                                          ),
                                          onPressed: widget.onAddWeight,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: paletteOf(context)
                                                .accentColor
                                                .withValues(alpha: .12),
                                            foregroundColor:
                                                paletteOf(context).accentColor,
                                            minimumSize: const Size(0, 34),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            tapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            textStyle: const TextStyle(
                                              fontFamily: 'NotoSansSC',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          icon: const Icon(
                                            CupertinoIcons.add,
                                            size: 14,
                                          ),
                                          label: Text(tr(context, '记体重')),
                                        ),
                                      if (widget.onAddFood != null)
                                        FilledButton.tonalIcon(
                                          key: const ValueKey(
                                            'month-day-add-food',
                                          ),
                                          onPressed: widget.onAddFood,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: paletteOf(context)
                                                .warmAccent
                                                .withValues(alpha: .12),
                                            foregroundColor:
                                                paletteOf(context).warmAccent,
                                            minimumSize: const Size(0, 34),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            tapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            textStyle: const TextStyle(
                                              fontFamily: 'NotoSansSC',
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.restaurant_outlined,
                                            size: 14,
                                          ),
                                          label: Text(tr(context, '记饮食')),
                                        ),
                                    ],
                                  )
                                else
                                  Text(
                                    tr(context, '点击顶部“记一笔”添加记录'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: paletteOf(context).secondary,
                                    ),
                                  ),
                              ],
                            ),
                          )
                          : PageView.builder(
                            key: ValueKey('record-pager'),
                            controller: controller,
                            itemCount: count,
                            allowImplicitScrolling: true,
                            onPageChanged: (i) => setState(() => index = i),
                            itemBuilder:
                                (c, i) => SingleChildScrollView(
                                  primary: false,
                                  physics:
                                      widget.measureRecord(
                                                max(1, box.maxWidth - 40),
                                              ) >
                                              height - 10 - headerHeight - 8
                                          ? ClampingScrollPhysics()
                                          : NeverScrollableScrollPhysics(),
                                  child: widget.recordBuilder(
                                    widget.records[i],
                                  ),
                                ),
                          ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _compactHeaderIcon(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) => Tooltip(
    message: tooltip,
    child: Material(
      color: color.withValues(alpha: .14),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: SizedBox(
          width: 22,
          height: 22,
          child: Icon(icon, size: 13, color: color),
        ),
      ),
    ),
  );
}
