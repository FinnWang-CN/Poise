import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'ai_service.dart';
import 'design.dart';
import 'form_sheet.dart';
import 'language.dart';
import 'meal_photo_store.dart';
import 'nutrition_core.dart';
import 'photo_compress.dart';

class AiFoodSheetResult {
  final List<FoodEntry> entries;
  final bool saveToFavorites;
  const AiFoodSheetResult({
    required this.entries,
    this.saveToFavorites = false,
  });
}

Future<AiFoodSheetResult?> showAiFoodEstimateSheet({
  required BuildContext context,
  required GeminiBodyService aiService,
  required MealType initialMeal,
  VoidCallback? onOpenAiConfig,
}) => showModalBottomSheet<AiFoodSheetResult>(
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
      (_) => _AiFoodEstimateSheet(
        aiService: aiService,
        initialMeal: initialMeal,
        onOpenAiConfig: onOpenAiConfig,
      ),
);

class _DraftRowState {
  bool selected;
  final TextEditingController name;
  final TextEditingController amount;
  final TextEditingController unit;
  final TextEditingController kcal;
  final TextEditingController protein;
  final TextEditingController carbs;
  final TextEditingController fat;
  final FoodEntry base;

  _DraftRowState(this.base)
    : selected = true,
      name = TextEditingController(text: base.name),
      amount = TextEditingController(text: _fmtNum(base.amount)),
      unit = TextEditingController(text: base.unit),
      kcal = TextEditingController(text: _fmtOpt(base.kcal)),
      protein = TextEditingController(text: _fmtOpt(base.protein)),
      carbs = TextEditingController(text: _fmtOpt(base.carbs)),
      fat = TextEditingController(text: _fmtOpt(base.fat));

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  static String _fmtOpt(double? v) => v == null ? '' : _fmtNum(v);

  double? _parseOpt(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return null;
    final n = double.tryParse(t);
    if (n == null || !n.isFinite || n < 0) return null;
    return n;
  }

  FoodEntry toEntry(MealType meal) {
    final parsedAmount = _parseOpt(amount.text) ?? base.amount;
    final parsedName = name.text.trim().isEmpty ? base.name : name.text.trim();
    final parsedUnit = unit.text.trim().isEmpty ? base.unit : unit.text.trim();
    return base.copyWith(
      name: parsedName,
      meal: meal,
      amount: parsedAmount <= 0 ? 1.0 : parsedAmount,
      unit: parsedUnit,
      kcal: _parseOpt(kcal.text),
      clearKcal: kcal.text.trim().isEmpty,
      protein: _parseOpt(protein.text),
      clearProtein: protein.text.trim().isEmpty,
      carbs: _parseOpt(carbs.text),
      clearCarbs: carbs.text.trim().isEmpty,
      fat: _parseOpt(fat.text),
      clearFat: fat.text.trim().isEmpty,
    );
  }

  void dispose() {
    name.dispose();
    amount.dispose();
    unit.dispose();
    kcal.dispose();
    protein.dispose();
    carbs.dispose();
    fat.dispose();
  }
}

class _AiFoodEstimateSheet extends StatefulWidget {
  final GeminiBodyService aiService;
  final MealType initialMeal;
  final VoidCallback? onOpenAiConfig;

  const _AiFoodEstimateSheet({
    required this.aiService,
    required this.initialMeal,
    this.onOpenAiConfig,
  });

  @override
  State<_AiFoodEstimateSheet> createState() => _AiFoodEstimateSheetState();
}

class _AiFoodEstimateSheetState extends State<_AiFoodEstimateSheet> {
  final _descCtrl = TextEditingController();
  late MealType _meal = widget.initialMeal;
  Uint8List? _imageBytes;
  String? _imageMime;
  String? _imageName;
  bool _imageCompressed = false;
  bool _loading = false;
  bool _saving = false;
  bool _saveToFavorites = false;
  String? _error;
  String _draftNotes = '';
  List<_DraftRowState>? _rows;

  @override
  void dispose() {
    _descCtrl.dispose();
    for (final r in _rows ?? const <_DraftRowState>[]) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _error = '未能读取所选图片，请换一张重试。');
        return;
      }
      final prepared = await preparePhotoForAi(
        bytes: bytes,
        extension: file.extension,
      );
      if (!mounted) return;
      setState(() {
        _imageBytes = prepared.bytes;
        _imageMime = prepared.mimeType;
        _imageName = file.name;
        _imageCompressed = prepared.compressed;
        _error = null;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '选择图片失败，请稍后重试。');
    }
  }

  Future<void> _runEstimate() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final draft = await widget.aiService.estimateFoodDraft(
        meal: _meal,
        description: _descCtrl.text,
        english: isEnglish(context),
        imageBase64: _imageBytes == null ? null : base64Encode(_imageBytes!),
        imageMimeType: _imageMime,
      );
      if (!mounted) return;
      if (draft.items.isEmpty) {
        setState(() {
          _loading = false;
          _error =
              draft.notes.isNotEmpty
                  ? draft.notes
                  : '未识别到可记录的食物，请补充更清晰的描述。';
        });
        return;
      }
      for (final old in _rows ?? const <_DraftRowState>[]) {
        old.dispose();
      }
      setState(() {
        _loading = false;
        _draftNotes = draft.notes;
        _rows = draft.items.map(_DraftRowState.new).toList();
      });
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'AI 估算失败，请检查网络与 API 配置后重试。';
      });
    }
  }

  void _backToInput() {
    for (final r in _rows ?? const <_DraftRowState>[]) {
      r.dispose();
    }
    setState(() {
      _rows = null;
      _draftNotes = '';
      _error = null;
    });
  }

  Future<void> _confirmSave() async {
    if (_saving) return;
    final rows = _rows;
    if (rows == null) return;
    final picked =
        rows.where((r) => r.selected).map((r) => r.toEntry(_meal)).toList();
    if (picked.isEmpty) {
      setState(() => _error = '请至少勾选一项食物。');
      return;
    }
    setState(() => _saving = true);
    String? savedPhotoId;
    if (_imageBytes != null) {
      savedPhotoId = await MealPhotoStore.instance.savePhoto(_imageBytes!);
    }
    if (!mounted) return;
    final entries =
        savedPhotoId == null
            ? picked
            : picked.map((e) => e.copyWith(photoId: savedPhotoId)).toList();
    Navigator.of(context).pop(
      AiFoodSheetResult(entries: entries, saveToFavorites: _saveToFavorites),
    );
  }

  Color _confidenceColor(String c, AppPalette p) => switch (c) {
    'high' => const Color(0xFF16A34A),
    'low' => const Color(0xFFF59E0B),
    _ => p.accentColor,
  };

  String _confidenceLabel(String c) => switch (c) {
    'high' => '置信度高',
    'low' => '请核对份量',
    _ => '置信度中',
  };

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final reviewing = _rows != null;
    return FormSheet(
      title: Text(tr(context, reviewing ? '核对并保存' : 'AI 记餐')),
      actions:
          reviewing
              ? [
                TextButton(
                  onPressed: _backToInput,
                  child: Text(tr(context, '重新估算')),
                ),
                TextButton(
                  key: const ValueKey('ai-food-confirm-save'),
                  onPressed: _saving ? null : _confirmSave,
                  style: TextButton.styleFrom(
                    textStyle: const TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(tr(context, '保存选中项')),
                ),
              ]
              : [
                TextButton(
                  onPressed: _loading ? null : () => Navigator.pop(context),
                  child: Text(tr(context, '取消')),
                ),
                TextButton(
                  key: const ValueKey('ai-food-estimate-submit'),
                  onPressed: _loading ? null : _runEstimate,
                  style: TextButton.styleFrom(
                    textStyle: const TextStyle(
                      fontFamily: 'NotoSansSC',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(tr(context, _loading ? '估算中…' : '开始估算')),
                ),
              ],
      child: SingleChildScrollView(
        child: reviewing ? _buildReview(context, p) : _buildInput(context, p),
      ),
    );
  }

  Widget _buildInput(BuildContext context, AppPalette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(context, '餐次'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final meal in MealType.values)
              ChoiceChip(
                label: Text(tr(context, meal.label)),
                selected: _meal == meal,
                onSelected:
                    _loading ? null : (_) => setState(() => _meal = meal),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          tr(context, '描述这顿吃了什么'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('ai-food-description'),
          controller: _descCtrl,
          enabled: !_loading,
          maxLines: 3,
          minLines: 2,
          decoration: InputDecoration(
            hintText: tr(context, '例如：一碗牛肉面加一个卤蛋，半杯无糖豆浆'),
            floatingLabelBehavior: FloatingLabelBehavior.never,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            OutlinedButton.icon(
              key: const ValueKey('ai-food-pick-photo'),
              onPressed: _loading ? null : _pickPhoto,
              icon: const Icon(CupertinoIcons.photo, size: 17),
              label: Text(
                tr(context, _imageBytes == null ? '添加食物照片' : '更换照片'),
              ),
            ),
            if (_imageBytes != null) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: tr(context, '移除照片'),
                onPressed:
                    _loading
                        ? null
                        : () => setState(() {
                          _imageBytes = null;
                          _imageMime = null;
                          _imageName = null;
                          _imageCompressed = false;
                        }),
                icon: const Icon(CupertinoIcons.xmark_circle, size: 19),
              ),
            ],
          ],
        ),
        if (_imageBytes != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(
                  _imageBytes!,
                  width: 56,
                  height: 56,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _imageName ?? tr(context, '已选择照片'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.secondary),
                    ),
                    if (_imageCompressed) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.greenAccent.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          tr(context, '已自动压缩'),
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: p.greenAccent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Text(
          tr(context, 'AI 估算结果会先展示给你核对与修改，确认后才会保存。未知营养素保持为空，不会当作 0。'),
          style: TextStyle(fontSize: 12, color: p.secondary),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.error.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(context, _error!),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                if (widget.onOpenAiConfig != null &&
                    _error!.contains('API Key'))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 28),
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenAiConfig!();
                      },
                      child: Text(tr(context, '前往配置 AI')),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildReview(BuildContext context, AppPalette p) {
    final rows = _rows!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_draftNotes.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.accentColor.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _draftNotes,
              style: TextStyle(fontSize: 12, color: p.text),
            ),
          ),
        for (var i = 0; i < rows.length; i++) ...[
          _buildDraftCard(context, p, rows[i], i),
          const SizedBox(height: 10),
        ],
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            tr(context, '同时收藏选中食物到常用餐'),
            style: const TextStyle(fontSize: 13),
          ),
          value: _saveToFavorites,
          onChanged: (v) => setState(() => _saveToFavorites = v ?? false),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              tr(context, _error!),
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildDraftCard(
    BuildContext context,
    AppPalette p,
    _DraftRowState row,
    int index,
  ) {
    final confColor = _confidenceColor(row.base.confidence, p);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: row.selected ? p.accentColor.withValues(alpha: .45) : p.line,
          width: .9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  key: ValueKey('ai-food-draft-check-$index'),
                  value: row.selected,
                  onChanged:
                      (v) => setState(() => row.selected = v ?? false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: row.name,
                  decoration: InputDecoration(
                    labelText: tr(context, '食物名称'),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: confColor.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  tr(context, _confidenceLabel(row.base.confidence)),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: confColor,
                  ),
                ),
              ),
              if (row.base.note.isNotEmpty)
                Text(
                  row.base.note,
                  style: TextStyle(fontSize: 11, color: p.secondary),
                ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, c) {
              final w = math.max(80.0, (c.maxWidth - 16) / 3);
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: row.amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr(context, '份量'),
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: row.unit,
                      decoration: InputDecoration(
                        labelText: tr(context, '单位'),
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      key: ValueKey('ai-food-draft-kcal-$index'),
                      controller: row.kcal,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'kcal',
                        hintText: '—',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: row.protein,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr(context, '蛋白 g'),
                        hintText: '—',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: row.carbs,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr(context, '碳水 g'),
                        hintText: '—',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: TextField(
                      controller: row.fat,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr(context, '脂肪 g'),
                        hintText: '—',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
