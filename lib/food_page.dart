import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'activity_core.dart';
import 'ai_service.dart';
import 'design.dart';
import 'food_ai_sheet.dart';
import 'food_charts.dart';
import 'form_sheet.dart';
import 'language.dart';
import 'meal_photo_store.dart';
import 'model.dart';
import 'nutrition_core.dart';
import 'photo_compress.dart';

Future<({FoodEntry entry, bool saveToFavorites})?> showManualFoodEntrySheet({
  required BuildContext context,
  MealType? initialMeal,
  FoodEntry? existing,
  Future<({Uint8List bytes, String name, String? extension})?> Function()?
  pickPhotoOverride,
}) async {
  final result = await _showFoodEntrySheetInternal(
    context: context,
    existing: existing,
    initialMeal: initialMeal ?? MealType.breakfast,
    pickPhotoOverride: pickPhotoOverride,
  );
  if (result is (FoodEntry, bool)) {
    return (entry: result.$1, saveToFavorites: result.$2);
  }
  return null;
}

Future<Object?> _showFoodEntrySheetInternal({
  required BuildContext context,
  required MealType initialMeal,
  FoodEntry? existing,
  Future<({Uint8List bytes, String name, String? extension})?> Function()?
  pickPhotoOverride,
}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final amountCtrl = TextEditingController(
    text:
        existing == null
            ? '1'
            : (existing.amount == existing.amount.roundToDouble()
                ? existing.amount.round().toString()
                : existing.amount.toStringAsFixed(1)),
  );
  final unitCtrl = TextEditingController(text: existing?.unit ?? '份');
  final kcalCtrl = TextEditingController(
    text: existing?.kcal?.round().toString() ?? '',
  );
  final proCtrl = TextEditingController(
    text: existing?.protein?.toStringAsFixed(1) ?? '',
  );
  final carbCtrl = TextEditingController(
    text: existing?.carbs?.toStringAsFixed(1) ?? '',
  );
  final fatCtrl = TextEditingController(
    text: existing?.fat?.toStringAsFixed(1) ?? '',
  );
  final fiberCtrl = TextEditingController(
    text: existing?.fiber?.toStringAsFixed(1) ?? '',
  );
  final sodiumCtrl = TextEditingController(
    text: existing?.sodium?.round().toString() ?? '',
  );
  var meal = existing?.meal ?? initialMeal;
  var addFav = false;
  var saving = false;
  List<String> currentPhotoIds = List<String>.from(existing?.photoIds ?? const []);
  final pendingPhotos = <Uint8List>[];
  String? photoError;
  final formKey = GlobalKey<FormState>();

  double? parseOpt(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final n = double.tryParse(t);
    if (n == null || !n.isFinite || n < 0) return null;
    return n;
  }

  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder:
        (c) => StatefulBuilder(
          builder:
              (c, setSheet) => FormSheet(
                title: Text(tr(context, existing == null ? '添加食物' : '编辑食物')),
                actions: [
                  if (existing != null)
                    TextButton(
                      onPressed: () => Navigator.pop(c, 'delete'),
                      child: Text(
                        tr(context, '删除'),
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: Text(tr(context, '取消')),
                  ),
                  TextButton(
                    key: const ValueKey('food-entry-save'),
                    onPressed:
                        saving
                            ? null
                            : () async {
                              if (!formKey.currentState!.validate()) return;
                              setSheet(() => saving = true);
                              final resolvedPhotoIds = List<String>.from(
                                currentPhotoIds,
                              );
                              if (pendingPhotos.isNotEmpty) {
                                final savedNew = await MealPhotoStore.instance
                                    .savePhotos(pendingPhotos);
                                for (final id in savedNew) {
                                  if (!resolvedPhotoIds.contains(id) &&
                                      resolvedPhotoIds.length <
                                          kMaxMealPhotos) {
                                    resolvedPhotoIds.add(id);
                                  }
                                }
                              }
                              if (!c.mounted) return;
                              final amount = parseOpt(amountCtrl.text) ?? 1.0;
                              final entry = FoodEntry(
                                id:
                                    existing?.id ??
                                    'food-${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 20)}',
                                name: nameCtrl.text.trim(),
                                meal: meal,
                                amount: amount <= 0 ? 1.0 : amount,
                                unit:
                                    unitCtrl.text.trim().isEmpty
                                        ? '份'
                                        : unitCtrl.text.trim(),
                                kcal: parseOpt(kcalCtrl.text),
                                protein: parseOpt(proCtrl.text),
                                carbs: parseOpt(carbCtrl.text),
                                fat: parseOpt(fatCtrl.text),
                                fiber: parseOpt(fiberCtrl.text),
                                sodium: parseOpt(sodiumCtrl.text),
                                potassium: existing?.potassium,
                                calcium: existing?.calcium,
                                vitC: existing?.vitC,
                                confidence: existing?.confidence ?? '',
                                note: existing?.note ?? '',
                                fromAi: existing?.fromAi ?? false,
                                photoIds: resolvedPhotoIds,
                              );
                              Navigator.pop(c, (entry, addFav));
                            },
                    style: TextButton.styleFrom(
                      textStyle: const TextStyle(
                        fontFamily: 'NotoSansSC',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Text(tr(context, '保存')),
                  ),
                ],
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final m in MealType.values)
                              ChoiceChip(
                                label: Text(tr(context, m.label)),
                                selected: meal == m,
                                onSelected: (_) => setSheet(() => meal = m),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Builder(
                          builder: (ctx) {
                            final p = paletteOf(ctx);
                            final totalPhotos =
                                currentPhotoIds.length + pendingPhotos.length;
                            final hasPhoto = totalPhotos > 0;
                            Future<void> pickPhoto() async {
                              final remaining = kMaxMealPhotos - totalPhotos;
                              if (remaining <= 0) {
                                setSheet(
                                  () => photoError = '单次最多添加 $kMaxMealPhotos 张照片。',
                                );
                                return;
                              }
                              try {
                                final added = <Uint8List>[];
                                var skipped = 0;
                                if (pickPhotoOverride != null) {
                                  final picked = await pickPhotoOverride();
                                  if (picked == null) return;
                                  final prepared = await preparePhotoForAi(
                                    bytes: picked.bytes,
                                    extension: picked.extension,
                                  );
                                  added.add(prepared.bytes);
                                } else {
                                  final picked = await FilePicker.platform
                                      .pickFiles(
                                        type: FileType.image,
                                        allowMultiple: true,
                                        withData: true,
                                      );
                                  if (picked == null || picked.files.isEmpty) {
                                    return;
                                  }
                                  for (final file in picked.files) {
                                    if (added.length >= remaining) {
                                      skipped++;
                                      continue;
                                    }
                                    final bytes = file.bytes;
                                    if (bytes == null || bytes.isEmpty) {
                                      continue;
                                    }
                                    final prepared = await preparePhotoForAi(
                                      bytes: bytes,
                                      extension: file.extension,
                                    );
                                    added.add(prepared.bytes);
                                  }
                                }
                                if (added.isEmpty) {
                                  setSheet(
                                    () => photoError = '未能读取所选图片，请换一张重试。',
                                  );
                                  return;
                                }
                                if (!c.mounted) return;
                                setSheet(() {
                                  pendingPhotos.addAll(added);
                                  photoError =
                                      skipped > 0
                                          ? '单次最多支持 $kMaxMealPhotos 张照片，已保留前 $kMaxMealPhotos 张。'
                                          : null;
                                });
                              } on FormatException catch (e) {
                                if (!c.mounted) return;
                                setSheet(() => photoError = e.message);
                              } catch (_) {
                                if (!c.mounted) return;
                                setSheet(
                                  () => photoError = '选择图片失败，请稍后重试。',
                                );
                              }
                            }

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (hasPhoto) ...[
                                  SizedBox(
                                    height: 60,
                                    child: ListView.separated(
                                      scrollDirection: Axis.horizontal,
                                      itemCount: totalPhotos,
                                      separatorBuilder:
                                          (_, __) => const SizedBox(width: 8),
                                      itemBuilder: (_, idx) {
                                        final isSaved =
                                            idx < currentPhotoIds.length;
                                        final pendingIdx =
                                            idx - currentPhotoIds.length;
                                        return SizedBox(
                                          width: 56,
                                          height: 60,
                                          child: Stack(
                                            children: [
                                              Positioned(
                                                left: 0,
                                                bottom: 0,
                                                child:
                                                    isSaved
                                                        ? MealPhotoThumb(
                                                          photoId:
                                                              currentPhotoIds[idx],
                                                          size: 48,
                                                          onTap:
                                                              () => showMealPhotoViewer(
                                                                ctx,
                                                                photoIds:
                                                                    currentPhotoIds,
                                                                initialIndex:
                                                                    idx,
                                                                title:
                                                                    nameCtrl
                                                                        .text
                                                                        .trim(),
                                                              ),
                                                        )
                                                        : GestureDetector(
                                                          onTap:
                                                              () => showMemoryPhotoViewer(
                                                                ctx,
                                                                images:
                                                                    pendingPhotos,
                                                                initialIndex:
                                                                    pendingIdx,
                                                                title:
                                                                    nameCtrl
                                                                        .text
                                                                        .trim(),
                                                              ),
                                                          child: ClipRRect(
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  10,
                                                                ),
                                                            child: Image.memory(
                                                              pendingPhotos[pendingIdx],
                                                              width: 48,
                                                              height: 48,
                                                              fit: BoxFit.cover,
                                                            ),
                                                          ),
                                                        ),
                                              ),
                                              if (!saving)
                                                Positioned(
                                                  right: 2,
                                                  top: 0,
                                                  child: InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                    onTap:
                                                        () => setSheet(() {
                                                          if (isSaved) {
                                                            currentPhotoIds
                                                                .removeAt(idx);
                                                          } else {
                                                            pendingPhotos
                                                                .removeAt(
                                                                  pendingIdx,
                                                                );
                                                          }
                                                          photoError = null;
                                                        }),
                                                    child: Container(
                                                      width: 18,
                                                      height: 18,
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                              alpha: .68,
                                                            ),
                                                        shape: BoxShape.circle,
                                                      ),
                                                      child: const Icon(
                                                        CupertinoIcons.xmark,
                                                        size: 10,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Row(
                                  children: [
                                    OutlinedButton.icon(
                                      key: const ValueKey(
                                        'food-entry-pick-photo',
                                      ),
                                      onPressed:
                                          (saving ||
                                                  totalPhotos >= kMaxMealPhotos)
                                              ? null
                                              : pickPhoto,
                                      style: OutlinedButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        minimumSize: const Size(0, 34),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                      ),
                                      icon: const Icon(
                                        CupertinoIcons.photo,
                                        size: 15,
                                      ),
                                      label: Text(
                                        tr(
                                          ctx,
                                          hasPhoto
                                              ? '继续添加（$totalPhotos/$kMaxMealPhotos）'
                                              : '添加照片',
                                        ),
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                    if (hasPhoto) ...[
                                      const SizedBox(width: 4),
                                      IconButton(
                                        key: const ValueKey(
                                          'food-entry-remove-photo',
                                        ),
                                        tooltip: tr(ctx, '清空照片'),
                                        visualDensity: VisualDensity.compact,
                                        onPressed:
                                            saving
                                                ? null
                                                : () => setSheet(() {
                                                  pendingPhotos.clear();
                                                  currentPhotoIds.clear();
                                                  photoError = null;
                                                }),
                                        icon: Icon(
                                          CupertinoIcons.xmark_circle,
                                          size: 19,
                                          color: p.secondary,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (photoError != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    tr(ctx, photoError!),
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('food-entry-name'),
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: tr(context, '食物名称'),
                            hintText: tr(context, '例如：水煮蛋'),
                          ),
                          validator:
                              (v) =>
                                  (v == null || v.trim().isEmpty)
                                      ? tr(context, '请输入食物名称')
                                      : null,
                        ),
                        const SizedBox(height: 10),
                        LayoutBuilder(
                          builder: (c, box) {
                            final w = math.max(80.0, (box.maxWidth - 16) / 3);
                            return Wrap(
                              spacing: 8,
                              runSpacing: 10,
                              children: [
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: amountCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '份量'),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: unitCtrl,
                                    decoration: InputDecoration(
                                      labelText: tr(context, '单位'),
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    key: const ValueKey('food-entry-kcal'),
                                    controller: kcalCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'kcal',
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: proCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '蛋白 g'),
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: carbCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '碳水 g'),
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: fatCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '脂肪 g'),
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: fiberCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '纤维 g'),
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: TextFormField(
                                    controller: sodiumCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: InputDecoration(
                                      labelText: tr(context, '钠 mg'),
                                      hintText: '—',
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tr(context, '留空的营养素会保持未知，不会按 0 统计。'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: paletteOf(c).secondary,
                          ),
                        ),
                        if (existing == null)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              tr(context, '同时保存到常用餐'),
                              style: const TextStyle(fontSize: 13),
                            ),
                            value: addFav,
                            onChanged:
                                (v) => setSheet(() => addFav = v ?? false),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
        ),
  );

  Future.delayed(const Duration(seconds: 1), () {
    nameCtrl.dispose();
    amountCtrl.dispose();
    unitCtrl.dispose();
    kcalCtrl.dispose();
    proCtrl.dispose();
    carbCtrl.dispose();
    fatCtrl.dispose();
    fiberCtrl.dispose();
    sodiumCtrl.dispose();
  });

  return result;
}

class FoodPage extends StatefulWidget {
  final BodyData bodyData;
  final FoodData foodData;
  final GeminiBodyService aiService;
  final Future<void> Function(FoodData next) onSave;
  final VoidCallback? onOpenAiConfig;
  final VoidCallback? onOpenProfile;
  final DateTime? focusedDay;
  final int focusVersion;
  final Future<({Uint8List bytes, String name, String? extension})?> Function()?
  pickPhotoOverride;
  final ActivityData? activityData;
  final bool autoFillActivityBurn;

  const FoodPage({
    super.key,
    required this.bodyData,
    required this.foodData,
    required this.aiService,
    required this.onSave,
    this.onOpenAiConfig,
    this.onOpenProfile,
    this.focusedDay,
    this.focusVersion = 0,
    this.pickPhotoOverride,
    this.activityData,
    this.autoFillActivityBurn = true,
  });

  @override
  State<FoodPage> createState() => _FoodPageState();
}

class _FoodPageState extends State<FoodPage> {
  late DateTime _day;
  bool _showMicros = false;

  @override
  void initState() {
    super.initState();
    _day = dayOf(widget.focusedDay ?? DateTime.now());
  }

  @override
  void didUpdateWidget(covariant FoodPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusVersion != oldWidget.focusVersion &&
        widget.focusedDay != null) {
      setState(() {
        _day = dayOf(widget.focusedDay!);
      });
    }
  }

  String get _dateKey => dateLabel(_day);
  FoodDayLog get _log => widget.foodData.day(_dateKey);
  FoodDaySummary get _summary => summarizeFoodDay(_log);

  void _shiftDay(int offset) {
    setState(() {
      _day = DateTime(_day.year, _day.month, _day.day + offset);
    });
  }

  Future<void> _updateDay(FoodDayLog next) =>
      widget.onSave(widget.foodData.withDay(next));

  String _formatOpt(double? value, String unit, {int decimals = 0}) {
    if (value == null) return '—';
    final s =
        decimals == 0
            ? value.round().toString()
            : value.toStringAsFixed(decimals);
    return unit.isEmpty ? s : '$s $unit';
  }

  MealType _defaultMealForNow() {
    final h = DateTime.now().hour;
    if (h < 10) return MealType.breakfast;
    if (h < 15) return MealType.lunch;
    if (h < 21) return MealType.dinner;
    return MealType.snack;
  }

  Future<void> _openAiSheet() async {
    final result = await showAiFoodEstimateSheet(
      context: context,
      aiService: widget.aiService,
      initialMeal: _defaultMealForNow(),
      onOpenAiConfig: widget.onOpenAiConfig,
    );
    if (result == null || result.entries.isEmpty || !mounted) return;
    var nextData = widget.foodData.withDay(
      _log.copyWith(entries: [..._log.entries, ...result.entries]),
    );
    if (result.saveToFavorites) {
      for (final e in result.entries) {
        nextData = nextData.withFavorite(e);
      }
    }
    await widget.onSave(nextData);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(context, '已记录 ${result.entries.length} 项食物'),
        ),
      ),
    );
  }

  Future<void> _editFoodEntry({FoodEntry? existing, MealType? initialMeal}) async {
    final result = await _showFoodEntrySheetInternal(
      context: context,
      existing: existing,
      initialMeal: initialMeal ?? _defaultMealForNow(),
      pickPhotoOverride: widget.pickPhotoOverride,
    );
    if (result == null || !mounted) return;
    if (result == 'delete' && existing != null) {
      await _updateDay(
        _log.copyWith(
          entries: _log.entries.where((e) => e.id != existing.id).toList(),
        ),
      );
      return;
    }
    if (result is (FoodEntry, bool)) {
      final entry = result.$1;
      final saveFav = result.$2;
      final nextEntries =
          existing == null
              ? [..._log.entries, entry]
              : _log.entries
                  .map((e) => e.id == existing.id ? entry : e)
                  .toList();
      var nextData = widget.foodData.withDay(
        _log.copyWith(entries: nextEntries),
      );
      if (saveFav) nextData = nextData.withFavorite(entry);
      await widget.onSave(nextData);
    }
  }

  Future<void> _openFavoritesSheet() async {
    final favs = widget.foodData.favorites;
    if (favs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '还没有常用餐，添加食物时可勾选收藏。'))),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (c) => SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(context, '常用餐'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: favs.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final f = favs[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(f.name),
                          subtitle: Text(
                            '${f.amount == f.amount.roundToDouble() ? f.amount.round() : f.amount} ${f.unit} · ${_formatOpt(f.kcal, 'kcal')}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: tr(context, '移除收藏'),
                                onPressed: () async {
                                  await widget.onSave(
                                    widget.foodData.withoutFavorite(f.id),
                                  );
                                  if (c.mounted) Navigator.pop(c);
                                },
                                icon: const Icon(
                                  CupertinoIcons.trash,
                                  size: 18,
                                ),
                              ),
                              FilledButton(
                                onPressed: () async {
                                  final copy = f.copyWith(
                                    id:
                                        'food-${DateTime.now().microsecondsSinceEpoch}-$i',
                                    meal: _defaultMealForNow(),
                                    fromAi: false,
                                    clearPhotoId: true,
                                  );
                                  await _updateDay(
                                    _log.copyWith(
                                      entries: [..._log.entries, copy],
                                    ),
                                  );
                                  if (c.mounted) Navigator.pop(c);
                                },
                                child: Text(tr(context, '添加')),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Future<void> _copyYesterday() async {
    final prevDay = DateTime(_day.year, _day.month, _day.day - 1);
    final prevLog = widget.foodData.day(dateLabel(prevDay));
    if (prevLog.entries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '前一天没有饮食记录可复制。'))),
      );
      return;
    }
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final copies = [
      for (var i = 0; i < prevLog.entries.length; i++)
        prevLog.entries[i].copyWith(
          id: 'copy-$stamp-$i',
          clearPhotoId: true,
        ),
    ];
    await _updateDay(_log.copyWith(entries: [..._log.entries, ...copies]));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr(context, '已复制 ${copies.length} 项记录'))),
    );
  }

  Future<void> _editNumberDialog({
    required String title,
    required String hint,
    required double? initial,
    required Future<void> Function(double?) onApply,
  }) async {
    final ctrl = TextEditingController(
      text: initial == null ? '' : initial.round().toString(),
    );
    final res = await showDialog<String>(
      context: context,
      builder:
          (c) => AlertDialog(
            title: Text(tr(context, title)),
            content: TextField(
              controller: ctrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: tr(context, hint),
                suffixText: 'kcal',
              ),
            ),
            actions: [
              if (initial != null)
                TextButton(
                  onPressed: () => Navigator.pop(c, '__clear__'),
                  child: Text(tr(context, '清除')),
                ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(tr(context, '取消')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, ctrl.text.trim()),
                child: Text(tr(context, '保存')),
              ),
            ],
          ),
    );
    Future.delayed(const Duration(seconds: 1), ctrl.dispose);
    if (res == null || !mounted) return;
    if (res == '__clear__' || res.isEmpty) {
      await onApply(null);
      return;
    }
    final parsed = double.tryParse(res);
    if (parsed != null && parsed.isFinite && parsed >= 0 && parsed <= 30000) {
      await onApply(parsed);
    }
  }

  Future<void> _editMealOverride(MealType meal) => _editNumberDialog(
    title: '${meal.label}热量校准',
    hint: '留空则按条目自动汇总',
    initial: _log.mealOverrides[meal],
    onApply: (val) async {
      final next = Map<MealType, double>.from(_log.mealOverrides);
      if (val == null) {
        next.remove(meal);
      } else {
        next[meal] = val;
      }
      await _updateDay(_log.copyWith(mealOverrides: next));
    },
  );

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final targets = calculateNutritionTargets(data: widget.bodyData);
    final summary = _summary;
    final isToday = _day == dayOf(DateTime.now());

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        // 1. Unified Plan A header row matching Today & Trends tabs.
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    tr(context, '饮食'),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                      color: p.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PoiseRoundHeaderIcon(
                key: const ValueKey('food-quick-favs'),
                icon: CupertinoIcons.star,
                tooltip: tr(context, '常用餐'),
                onPressed: _openFavoritesSheet,
              ),
              const SizedBox(width: 8),
              PoiseRoundHeaderIcon(
                key: const ValueKey('food-quick-copy-yesterday'),
                icon: CupertinoIcons.doc_on_doc,
                tooltip: tr(context, '复制昨日'),
                onPressed: _copyYesterday,
              ),
              const SizedBox(width: 8),
              PoiseRoundHeaderIcon(
                key: const ValueKey('food-ai-header-btn'),
                icon: CupertinoIcons.sparkles,
                tooltip: tr(context, 'AI 记餐'),
                color: p.accentColor,
                onPressed: _openAiSheet,
              ),
            ],
          ),
        ),
        _buildDateSwitcher(context, p, isToday),
        const SizedBox(height: 12),
        _buildSummaryCard(context, p, isDark, summary, targets),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('food-quick-ai'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _openAiSheet,
                icon: const Icon(CupertinoIcons.sparkles, size: 16),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(context, 'AI 记餐'), maxLines: 1),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('food-quick-add'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: p.surface,
                  side: BorderSide(color: p.line, width: .8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => _editFoodEntry(),
                icon: const Icon(CupertinoIcons.add, size: 16),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(context, '手动添加'), maxLines: 1),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final meal in MealType.values) ...[
          _buildMealCard(context, p, meal, summary),
          const SizedBox(height: 12),
        ],
        _buildCalibrationCard(context, p),
      ],
    );
  }

  Widget _buildDateSwitcher(BuildContext context, AppPalette p, bool isToday) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: poiseCardDecoration(context, radius: 14),
        child: Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => _shiftDay(-1),
              icon: const Icon(CupertinoIcons.chevron_back, size: 16),
            ),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap:
                    isToday
                        ? null
                        : () => setState(() => _day = dayOf(DateTime.now())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    isToday ? '$_dateKey · ${tr(context, '今天')}' : _dateKey,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: isToday ? null : () => _shiftDay(1),
              icon: const Icon(CupertinoIcons.chevron_forward, size: 16),
            ),
          ],
        ),
      );

  Widget _buildSummaryCard(
    BuildContext context,
    AppPalette p,
    bool isDark,
    FoodDaySummary summary,
    NutritionTargets? targets,
  ) {
    final cal = summary.totalKcal;
    final manualActivity = _log.activityKcal;
    final activityDay =
        widget.activityData == null ? null : widget.activityData!.days[_dateKey];
    final latestWeightKg = () {
      final all = widget.bodyData.allRecords.toList()..sort(compareMeasurements);
      return all.isEmpty ? widget.bodyData.goal : all.last.kg;
    }();
    final syncedBurn =
        (manualActivity == null && widget.autoFillActivityBurn)
            ? activityDay?.effectiveBurnKcal(weightKg: latestWeightKg)
            : null;
    final activity = manualActivity ?? syncedBurn;
    final isSyncedBurn = manualActivity == null && syncedBurn != null;
    final isEstimatedBurn =
        isSyncedBurn && (activityDay?.isBurnEstimated ?? false);
    final activitySteps = activityDay?.steps;
    final net = cal == null ? null : cal - (activity ?? 0);
    final status =
        (cal != null && cal > 0 && targets != null)
            ? evaluateNutrientStatus(cal, targets.calorie)
            : null;
    final ringColor =
        cal == null || cal <= 0
            ? p.accentColor
            : foodStatusColor(status, p);
    final targetMid =
        targets == null
            ? null
            : (targets.calorie.low + targets.calorie.high) / 2.0;
    final ringProgress =
        (cal == null || cal <= 0)
            ? 0.0
            : targetMid != null && targetMid > 0
            ? (cal / targetMid).clamp(0.08, 1.0)
            : 0.72;
    final pctText =
        (cal != null && cal > 0 && targetMid != null && targetMid > 0)
            ? '${((cal / targetMid) * 100).round()}%'
            : null;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: poiseCardDecoration(context, radius: 24, tinted: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AppleRing(
                size: 78,
                strokeWidth: 8.5,
                progress: ringProgress,
                color: ringColor,
                trackColor: ringColor.withValues(alpha: isDark ? .20 : .15),
                child:
                    pctText != null
                        ? Text(
                          pctText,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        )
                        : Icon(
                          CupertinoIcons.flame_fill,
                          size: 24,
                          color: ringColor,
                        ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            tr(
                              context,
                              summary.kcalOverridden ? '今日摄入（已校准）' : '今日摄入',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: p.secondary,
                            ),
                          ),
                        ),
                        if (status != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            tr(context, status.label),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: ringColor,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            cal == null ? '—' : '${cal.round()}',
                            key: const ValueKey('food-total-kcal'),
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.8,
                              color: p.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'kcal',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: p.secondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (targets != null)
                      Text(
                        '${tr(context, targets.mode.label)} · ${targets.calorie.low.round()}–${targets.calorie.high.round()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.secondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    if (activity != null || net != null || (activitySteps != null && activitySteps > 0))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 2,
                          children: [
                            if (activity != null)
                              Text(
                                '${tr(context, '运动消耗')} ${activity.round()}${isSyncedBurn ? ' · ${tr(context, isEstimatedBurn ? '步数' : '同步')}' : ''}',
                                key: const ValueKey('food-activity-burn'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.warmAccent,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if (activitySteps != null && activitySteps > 0)
                              Text(
                                '${formatSteps(activitySteps)} ${tr(context, '步')}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.accentColor,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            if (activity != null && net != null)
                              Text(
                                '${tr(context, '净摄入')} ${net.round()}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.secondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (summary.missingKcalCount > 0) ...[
            const SizedBox(height: 10),
            Text(
              tr(
                context,
                '有 ${summary.missingKcalCount} 项食物未填写热量，未计入合计。',
              ),
              style: TextStyle(fontSize: 11.5, color: p.warmAccent),
            ),
          ],
          if (targets == null && widget.onOpenProfile != null) ...[
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onOpenProfile,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.accentColor.withValues(alpha: isDark ? .16 : .09),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  tr(context, '补充身体档案（性别与出生年份）以查看每日热量与蛋白目标 →'),
                  style: TextStyle(
                    fontSize: 12,
                    color: p.accentColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
          if (targets != null && targets.restrictions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.warmAccent.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                targets.restrictions.map((r) => tr(context, r)).join(' '),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 18),
          MacroRatioBar(
            protein: summary.protein,
            carbs: summary.carbs,
            fat: summary.fat,
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: () => setState(() => _showMicros = !_showMicros),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      tr(context, _showMicros ? '收起微量营养素' : '展开微量营养素'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.secondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Icon(
                    _showMicros
                        ? CupertinoIcons.chevron_up
                        : CupertinoIcons.chevron_down,
                    size: 13,
                    color: p.secondary,
                  ),
                ],
              ),
            ),
          ),
          if (_showMicros) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _microTag(context, p, '膳食纤维', summary.fiber, 'g'),
                _microTag(context, p, '钠', summary.sodium, 'mg'),
                _microTag(context, p, '钾', summary.potassium, 'mg'),
                _microTag(context, p, '钙', summary.calcium, 'mg'),
                _microTag(context, p, '维C', summary.vitC, 'mg'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _microTag(
    BuildContext context,
    AppPalette p,
    String label,
    double? value,
    String unit,
  ) => Text(
    '${tr(context, label)} ${_formatOpt(value, unit, decimals: unit == 'g' ? 1 : 0)}',
    style: TextStyle(fontSize: 12, color: p.secondary),
  );

  Widget _buildMealCard(
    BuildContext context,
    AppPalette p,
    MealType meal,
    FoodDaySummary summary,
  ) {
    final items = _log.entries.where((e) => e.meal == meal).toList();
    final mealKcal = summary.mealKcal[meal];
    final overridden = _log.mealOverrides.containsKey(meal);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: poiseCardDecoration(context, radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            Row(
              children: [
                () {
                  final (icon, color) = switch (meal) {
                    MealType.breakfast => (
                      CupertinoIcons.sunrise_fill,
                      p.warmAccent,
                    ),
                    MealType.lunch => (
                      CupertinoIcons.sun_max_fill,
                      p.greenAccent,
                    ),
                    MealType.dinner => (
                      CupertinoIcons.moon_fill,
                      const Color(0xFF6C63FF),
                    ),
                    MealType.snack => (
                      CupertinoIcons.sparkles,
                      p.cyanAccent,
                    ),
                  };
                  return Container(
                    width: 28,
                    height: 28,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.13),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 15, color: color),
                  );
                }(),
                Flexible(
                  child: Text(
                    tr(context, meal.label),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    mealKcal == null
                        ? '— kcal'
                        : '${mealKcal.round()} kcal${overridden ? ' (${tr(context, '已校准')})' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: overridden ? p.accentColor : p.secondary,
                      fontWeight:
                          overridden ? FontWeight.w600 : FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: tr(context, '餐次热量校准'),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 34,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => _editMealOverride(meal),
                  icon: Icon(
                    CupertinoIcons.slider_horizontal_3,
                    size: 16,
                    color: overridden ? p.accentColor : p.secondary,
                  ),
                ),
                IconButton(
                  tooltip: tr(context, '添加食物'),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 34,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => _editFoodEntry(initialMeal: meal),
                  icon: Icon(
                    CupertinoIcons.add_circled,
                    size: 19,
                    color: p.accentColor,
                  ),
                ),
              ],
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  tr(context, '暂无记录'),
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              )
            else
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                InkWell(
                  onTap: () => _editFoodEntry(existing: items[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        if (items[i].photoIds.isNotEmpty) ...[
                          MealPhotoThumb(
                            photoId: items[i].photoIds.first,
                            badgeCount: items[i].photoIds.length,
                            size: 46,
                            onTap:
                                () => showMealPhotoViewer(
                                  context,
                                  photoIds: items[i].photoIds,
                                  title: items[i].name,
                                ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      items[i].name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (items[i].fromAi) ...[
                                    const SizedBox(width: 4),
                                    Icon(
                                      CupertinoIcons.sparkles,
                                      size: 12,
                                      color: p.accentColor,
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                '${items[i].amount == items[i].amount.roundToDouble() ? items[i].amount.round() : items[i].amount} ${items[i].unit}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatOpt(items[i].kcal, 'kcal'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        IconButton(
                          tooltip: tr(context, '收藏为常用餐'),
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await widget.onSave(
                              widget.foodData.withFavorite(items[i]),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(tr(context, '已收藏到常用餐')),
                                ),
                              );
                            }
                          },
                          icon: Icon(
                            CupertinoIcons.star,
                            size: 16,
                            color: p.secondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
        ],
      ),
    );
  }

  Widget _buildCalibrationCard(BuildContext context, AppPalette p) => Container(
    decoration: poiseCardDecoration(context, radius: 18),
    child: Column(
      children: [
        ListTile(
          dense: true,
          leading: Icon(
            CupertinoIcons.flame,
            size: 19,
            color: p.accentColor,
          ),
          title: Text(tr(context, '运动消耗')),
          trailing: Text(
            _formatOpt(_log.activityKcal, 'kcal'),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
          onTap:
              () => _editNumberDialog(
                title: '运动消耗',
                hint: '输入当日活动消耗',
                initial: _log.activityKcal,
                onApply:
                    (val) => _updateDay(
                      _log.copyWith(
                        activityKcal: val,
                        clearActivityKcal: val == null,
                      ),
                    ),
              ),
        ),
        const Divider(height: 1, indent: 52),
        ListTile(
          dense: true,
          leading: Icon(
            CupertinoIcons.slider_horizontal_3,
            size: 19,
            color: p.accentColor,
          ),
          title: Text(tr(context, '全天热量校准')),
          trailing: Text(
            _formatOpt(_log.calorieOverride, 'kcal'),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: _log.calorieOverride != null ? p.accentColor : p.text,
            ),
          ),
          onTap:
              () => _editNumberDialog(
                title: '全天热量校准',
                hint: '留空则按餐次汇总',
                initial: _log.calorieOverride,
                onApply:
                    (val) => _updateDay(
                      _log.copyWith(
                        calorieOverride: val,
                        clearCalorieOverride: val == null,
                      ),
                    ),
              ),
        ),
      ],
    ),
  );
}
