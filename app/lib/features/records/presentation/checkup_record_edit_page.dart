import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../members/application/members_controller.dart';
import '../../members/domain/date_only.dart';
import '../application/records_controller.dart';
import '../domain/metric.dart';
import '../domain/record.dart';
import '../domain/record_item_draft.dart';
import 'metric_search_sheet.dart';
import 'record_ui.dart';

/// 新增 / 编辑体检报告（手动逐项录入指标，草稿自动保存）。
class CheckupRecordEditPage extends ConsumerStatefulWidget {
  const CheckupRecordEditPage({
    super.key,
    required this.memberId,
    this.recordId,
    this.initialRecord,
  });

  final String memberId;
  final String? recordId;
  final HealthRecord? initialRecord;

  @override
  ConsumerState<CheckupRecordEditPage> createState() =>
      _CheckupRecordEditPageState();
}

class _EditableItem {
  _EditableItem({required this.uid, required this.draft});

  final int uid;
  final RecordItemDraft draft;
}

class _CheckupRecordEditPageState
    extends ConsumerState<CheckupRecordEditPage> {
  final _titleController = TextEditingController();
  final _facilityController = TextEditingController();
  final _dateController = TextEditingController();
  final _notesController = TextEditingController();
  final List<_EditableItem> _items = [];
  int _nextUid = 1;

  late final String _draftKey;
  bool _initialized = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey =
        'record_draft:${widget.memberId}:${RecordTypes.checkup}:${widget.recordId ?? 'new'}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _facilityController.dispose();
    _dateController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  ({int gender, String? birthDate}) _memberInfo() {
    final state = ref.read(membersControllerProvider);
    for (final member in state.members) {
      if (member.id == widget.memberId) {
        return (gender: member.gender, birthDate: member.birthDate);
      }
    }
    return (gender: 0, birthDate: null);
  }

  Future<void> _initForm() async {
    if (_initialized) return;
    var membersState = ref.read(membersControllerProvider);
    if (!membersState.loaded && membersState.members.isEmpty) {
      await ref.read(membersControllerProvider.notifier).load();
      if (!mounted) return;
      membersState = ref.read(membersControllerProvider);
    }
    final info = _memberInfo();
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;

    if (draft != null) {
      _titleController.text = draft['title'] as String? ?? '';
      _facilityController.text = draft['facility'] as String? ?? '';
      _dateController.text = draft['occurredAt'] as String? ?? '';
      _notesController.text = draft['notes'] as String? ?? '';
      final rawItems = draft['items'];
      if (rawItems is List) {
        for (final raw in rawItems) {
          if (raw is Map) {
            _items.add(
              _EditableItem(
                uid: _nextUid++,
                draft: RecordItemDraft.fromJson(
                  Map<String, dynamic>.from(raw),
                  memberGender: info.gender,
                  memberBirthDate: info.birthDate,
                ),
              ),
            );
          }
        }
      }
    } else if (widget.initialRecord != null) {
      final record = widget.initialRecord!;
      _titleController.text = record.title ?? '';
      _facilityController.text = record.facility ?? '';
      _dateController.text = formatRecordDateOnly(record.occurredAt);
      _notesController.text = record.notes ?? '';
      for (final item in record.items) {
        _items.add(
          _EditableItem(
            uid: _nextUid++,
            draft: RecordItemDraft.fromRecordItem(
              item,
              memberGender: info.gender,
              memberBirthDate: info.birthDate,
            ),
          ),
        );
      }
    } else {
      _dateController.text = formatDateOnlyDate(DateTime.now());
    }

    if (!mounted) return;
    setState(() => _initialized = true);
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'title': _titleController.text.trim(),
      'facility': _facilityController.text.trim(),
      'occurredAt': _dateController.text.trim(),
      'notes': _notesController.text.trim(),
      'items': _items.map((entry) => entry.draft.toJson()).toList(),
    });
  }

  void _onFieldChanged() {
    unawaited(_saveDraft());
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickMetric() async {
    final result = await showMetricSearchSheet(context);
    if (!mounted || result == null) return;
    final info = _memberInfo();
    RecordItemDraft? draft;
    if (result is Metric) {
      draft = RecordItemDraft.fromMetric(
        result,
        memberGender: info.gender,
        memberBirthDate: info.birthDate,
      );
    } else if (result is String && result.trim().isNotEmpty) {
      final name = result.trim();
      draft = RecordItemDraft(
        name: name,
        rawName: name,
        memberGender: info.gender,
        memberBirthDate: info.birthDate,
      );
    }
    if (draft == null) return;
    setState(() {
      _items.add(_EditableItem(uid: _nextUid++, draft: draft!));
    });
    unawaited(_saveDraft());
  }

  Future<void> _editItem(int index) async {
    final draft = _items[index].draft;
    final refs = draft.effectiveReference;
    final result = await showDialog<_ItemEditResult>(
      context: context,
      builder: (_) => _ItemEditDialog(
        initialName: draft.name,
        initialUnit: draft.unit ?? '',
        initialMin: refs.min,
        initialMax: refs.max,
        initialText: refs.text ?? '',
      ),
    );
    if (!mounted || result == null) return;
    final initialText = (refs.text ?? '').trim();
    final textUnchanged = result.refText == initialText;
    final refsChanged = result.refMin != refs.min ||
        result.refMax != refs.max ||
        (result.refText.isEmpty ? null : result.refText) !=
            (initialText.isEmpty ? null : initialText);
    final wasAuto = draft.refsAuto;
    setState(() {
      draft.name = result.name;
      draft.unit = result.unit.isEmpty ? null : result.unit;
      if (refsChanged) {
        // 自动范围只改了上下限时，丢弃旧的自动说明文字，改由新上下限展示
        final overrideText =
            (wasAuto && textUnchanged) ? null : result.refText;
        draft.overrideReference(
          min: result.refMin,
          max: result.refMax,
          text: overrideText,
        );
      }
    });
    unawaited(_saveDraft());
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final dateText = _dateController.text.trim();
    if (dateText.isEmpty) {
      _showMessage('请填写体检日期');
      return;
    }
    if (parseDateOnlyText(dateText) == null) {
      _showMessage('日期格式应为 YYYY-MM-DD');
      return;
    }
    if (_items.isEmpty) {
      _showMessage('请至少添加一项指标');
      return;
    }
    for (final entry in _items) {
      if (!entry.draft.hasValue) {
        _showMessage('请填写「${entry.draft.name}」的数值或结果');
        return;
      }
    }
    FocusScope.of(context).unfocus();

    final title = _titleController.text.trim();
    final facility = _facilityController.text.trim();
    final notes = _notesController.text.trim();
    final itemsPayload = _items.map((entry) => entry.draft.toPayload()).toList();
    final controller =
        ref.read(recordsControllerProvider(widget.memberId).notifier);

    setState(() => _submitting = true);
    try {
      if (widget.recordId == null) {
        await controller.create(
          type: RecordTypes.checkup,
          title: title.isEmpty ? null : title,
          occurredAt: dateText,
          facility: facility.isEmpty ? null : facility,
          notes: notes.isEmpty ? null : notes,
          items: itemsPayload,
        );
      } else {
        await controller.update(widget.recordId!, {
          'title': title.isEmpty ? null : title,
          'facility': facility.isEmpty ? null : facility,
          'notes': notes.isEmpty ? null : notes,
          'occurredAt': dateText,
          'items': itemsPayload,
        });
      }
      await ref.read(localStoreProvider).remove(_draftKey);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/records');
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除体检报告'),
        content: const Text('确定删除这条体检报告吗？删除后记录列表将不再显示。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('record_delete_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      await ref
          .read(recordsControllerProvider(widget.memberId).notifier)
          .delete(widget.recordId!);
      await ref.read(localStoreProvider).remove(_draftKey);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/records');
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('删除失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _buildItemCard(int index) {
    final theme = Theme.of(context);
    final entry = _items[index];
    final draft = entry.draft;
    final refs = draft.effectiveReference;
    final flag = draft.flag;
    return Card(
      key: ValueKey('checkup_item_card_${entry.uid}'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        draft.name.isEmpty ? '未命名指标' : draft.name,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (draft.category.isNotEmpty)
                        Text(
                          draft.category,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('checkup_item_edit_$index'),
                  tooltip: '编辑指标',
                  icon: const Icon(Icons.tune, size: 20),
                  onPressed: () => unawaited(_editItem(index)),
                ),
                IconButton(
                  key: Key('checkup_item_remove_$index'),
                  tooltip: '移除指标',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () {
                    setState(() => _items.removeAt(index));
                    unawaited(_saveDraft());
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextFormField(
                    key: Key('checkup_item_value_$index'),
                    initialValue: draft.valueText,
                    decoration: InputDecoration(
                      labelText: '数值 / 结果',
                      isDense: true,
                      suffixText: draft.unit,
                    ),
                    onChanged: (value) {
                      setState(() => draft.valueText = value);
                      unawaited(_saveDraft());
                    },
                  ),
                ),
                const SizedBox(width: 12),
                RecordFlagChip(flag: flag),
              ],
            ),
            if (!refs.isEmpty || (draft.unit ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 4),
                child: Text(
                  [
                    if (!refs.isEmpty)
                      '参考范围 ${refs.display}${(draft.unit ?? '').isNotEmpty ? ' ${draft.unit}' : ''}',
                    if (refs.isEmpty && (draft.unit ?? '').isNotEmpty)
                      '单位 ${draft.unit}',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.recordId == null ? '新增体检报告' : '编辑体检报告';
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (widget.recordId != null)
            IconButton(
              key: const Key('record_delete_button'),
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline),
              onPressed: _submitting ? null : _confirmDelete,
            ),
        ],
      ),
      body: !_initialized
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      key: const Key('checkup_title_field'),
                      controller: _titleController,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: '报告名称（选填）',
                        hintText: '例如：2026 年体检',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('checkup_facility_field'),
                      controller: _facilityController,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: '体检机构（选填）',
                        hintText: '例如：市第一人民医院',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('checkup_date_field'),
                      controller: _dateController,
                      maxLength: 10,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: '体检日期',
                        hintText: 'YYYY-MM-DD',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '指标项（${_items.length}）',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        OutlinedButton.icon(
                          key: const Key('checkup_add_item_button'),
                          onPressed: _pickMetric,
                          icon: const Icon(Icons.add),
                          label: const Text('添加指标'),
                        ),
                      ],
                    ),
                    if (_items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          '还没有指标，点击“添加指标”搜索标准指标，或手动填写名称',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      )
                    else
                      for (var i = 0; i < _items.length; i++) _buildItemCard(i),
                    const SizedBox(height: 16),
                    TextFormField(
                      key: const Key('checkup_notes_field'),
                      controller: _notesController,
                      maxLength: 2000,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '备注（选填）',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('checkup_save_button'),
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('保存'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _ItemEditResult {
  const _ItemEditResult({
    required this.name,
    required this.unit,
    this.refMin,
    this.refMax,
    required this.refText,
  });

  final String name;
  final String unit;
  final double? refMin;
  final double? refMax;
  final String refText;
}

class _ItemEditDialog extends StatefulWidget {
  const _ItemEditDialog({
    required this.initialName,
    required this.initialUnit,
    required this.initialMin,
    required this.initialMax,
    required this.initialText,
  });

  final String initialName;
  final String initialUnit;
  final double? initialMin;
  final double? initialMax;
  final String initialText;

  @override
  State<_ItemEditDialog> createState() => _ItemEditDialogState();
}

class _ItemEditDialogState extends State<_ItemEditDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _unitController;
  late final TextEditingController _minController;
  late final TextEditingController _maxController;
  late final TextEditingController _textController;

  String? _nameError;
  String? _minError;
  String? _maxError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _unitController = TextEditingController(text: widget.initialUnit);
    _minController = TextEditingController(
      text: widget.initialMin == null ? '' : formatNumber(widget.initialMin!),
    );
    _maxController = TextEditingController(
      text: widget.initialMax == null ? '' : formatNumber(widget.initialMax!),
    );
    _textController = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _unitController.dispose();
    _minController.dispose();
    _maxController.dispose();
    _textController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    final unit = _unitController.text.trim();
    final minText = _minController.text.trim();
    final maxText = _maxController.text.trim();
    final refText = _textController.text.trim();
    final min = minText.isEmpty ? null : double.tryParse(minText);
    final max = maxText.isEmpty ? null : double.tryParse(maxText);
    setState(() {
      _nameError = name.isEmpty ? '请输入指标名称' : null;
      _minError = (minText.isNotEmpty && min == null) ? '请输入数字' : null;
      _maxError = (maxText.isNotEmpty && max == null) ? '请输入数字' : null;
    });
    if (_nameError != null || _minError != null || _maxError != null) {
      return;
    }
    Navigator.of(context).pop(
      _ItemEditResult(
        name: name,
        unit: unit,
        refMin: min,
        refMax: max,
        refText: refText,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('编辑指标'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('checkup_item_edit_name'),
              controller: _nameController,
              maxLength: 128,
              decoration: InputDecoration(
                labelText: '指标名称',
                counterText: '',
                errorText: _nameError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_unit'),
              controller: _unitController,
              maxLength: 32,
              decoration: const InputDecoration(
                labelText: '单位（选填）',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_min'),
              controller: _minController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '参考范围下限（选填）',
                helperText: '按报告印刷值填写，留空则使用词典默认范围',
                errorText: _minError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_max'),
              controller: _maxController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                labelText: '参考范围上限（选填）',
                errorText: _maxError,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('checkup_item_edit_ref_text'),
              controller: _textController,
              maxLength: 128,
              decoration: const InputDecoration(
                labelText: '参考范围说明（选填）',
                hintText: '例如：阴性、9–50',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('checkup_item_edit_save_button'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
