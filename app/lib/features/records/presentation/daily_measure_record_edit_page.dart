import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../members/application/members_controller.dart';
import '../../members/domain/date_only.dart';
import '../application/records_controller.dart';
import '../data/metrics_repository.dart';
import '../domain/metric.dart';
import '../domain/record.dart';
import '../domain/record_item_draft.dart';
import '../domain/record_prefill.dart';
import 'record_ui.dart';

class DailyMeasureField {
  const DailyMeasureField({
    required this.key,
    required this.label,
    required this.metricCode,
    required this.unit,
    required this.hint,
  });

  /// 表单字段标识（血压 sbp/dbp、血糖 glu、体重 weight、体温 temp、心率 hr）
  final String key;
  final String label;
  final String metricCode;
  final String unit;
  final String hint;
}

class DailyMeasureKind {
  const DailyMeasureKind({
    required this.id,
    required this.label,
    required this.icon,
    required this.fields,
  });

  final String id;
  final String label;
  final IconData icon;
  final List<DailyMeasureField> fields;
}

const List<DailyMeasureKind> dailyMeasureKinds = [
  DailyMeasureKind(
    id: 'bp',
    label: '血压',
    icon: Icons.favorite_outline,
    fields: [
      DailyMeasureField(
        key: 'sbp',
        label: '收缩压',
        metricCode: 'SBP',
        unit: 'mmHg',
        hint: '例如：120',
      ),
      DailyMeasureField(
        key: 'dbp',
        label: '舒张压',
        metricCode: 'DBP',
        unit: 'mmHg',
        hint: '例如：80',
      ),
    ],
  ),
  DailyMeasureKind(
    id: 'glu',
    label: '血糖',
    icon: Icons.water_drop_outlined,
    fields: [
      DailyMeasureField(
        key: 'glu',
        label: '空腹血糖',
        metricCode: 'GLU',
        unit: 'mmol/L',
        hint: '例如：5.6',
      ),
    ],
  ),
  DailyMeasureKind(
    id: 'weight',
    label: '体重',
    icon: Icons.monitor_weight_outlined,
    fields: [
      DailyMeasureField(
        key: 'weight',
        label: '体重',
        metricCode: 'BW',
        unit: 'kg',
        hint: '例如：60',
      ),
    ],
  ),
  DailyMeasureKind(
    id: 'temp',
    label: '体温',
    icon: Icons.thermostat_outlined,
    fields: [
      DailyMeasureField(
        key: 'temp',
        label: '体温',
        metricCode: 'BT',
        unit: '℃',
        hint: '例如：36.5',
      ),
    ],
  ),
  DailyMeasureKind(
    id: 'hr',
    label: '心率',
    icon: Icons.monitor_heart_outlined,
    fields: [
      DailyMeasureField(
        key: 'hr',
        label: '心率',
        metricCode: 'HR',
        unit: '次/分',
        hint: '例如：75',
      ),
    ],
  ),
];

/// 新增 / 编辑日常测量（血压 / 血糖 / 体重 / 体温 / 心率快捷录入，草稿自动保存）。
class DailyMeasureRecordEditPage extends ConsumerStatefulWidget {
  const DailyMeasureRecordEditPage({
    super.key,
    required this.memberId,
    this.recordId,
    this.initialRecord,
    this.prefill,
  });

  final String memberId;
  final String? recordId;
  final HealthRecord? initialRecord;
  final RecordPrefill? prefill;

  @override
  ConsumerState<DailyMeasureRecordEditPage> createState() =>
      _DailyMeasureRecordEditPageState();
}

class _DailyMeasureRecordEditPageState
    extends ConsumerState<DailyMeasureRecordEditPage> {
  final Map<String, TextEditingController> _controllers = {
    for (final kind in dailyMeasureKinds)
      for (final field in kind.fields) field.key: TextEditingController(),
  };
  final _dateController = TextEditingController();
  final _timeController = TextEditingController();
  final _notesController = TextEditingController();
  final Map<String, Metric> _metricCache = {};

  String _kindId = dailyMeasureKinds.first.id;
  late final String _draftKey;
  bool _initialized = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey =
        'record_draft:${widget.memberId}:${RecordTypes.dailyMeasure}:${widget.recordId ?? 'new'}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _dateController.dispose();
    _timeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  DailyMeasureKind get _currentKind {
    for (final kind in dailyMeasureKinds) {
      if (kind.id == _kindId) return kind;
    }
    return dailyMeasureKinds.first;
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
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;

    if (draft != null) {
      final kindId = draft['kind'] as String?;
      if (kindId != null &&
          dailyMeasureKinds.any((kind) => kind.id == kindId)) {
        _kindId = kindId;
      }
      _dateController.text = draft['occurredAt'] as String? ?? '';
      _timeController.text = draft['time'] as String? ?? '';
      _notesController.text = draft['notes'] as String? ?? '';
      final values = draft['values'];
      if (values is Map) {
        values.forEach((key, value) {
          final controller = _controllers[key.toString()];
          if (controller != null && value is String) {
            controller.text = value;
          }
        });
      }
    } else if (widget.initialRecord != null) {
      final record = widget.initialRecord!;
      _kindId = _detectKind(record);
      _dateController.text = formatRecordDateOnly(record.occurredAt);
      final local = record.occurredAt.toLocal();
      String two(int value) => value.toString().padLeft(2, '0');
      _timeController.text = '${two(local.hour)}:${two(local.minute)}';
      _notesController.text = record.notes ?? '';
      final kind = _currentKind;
      for (final field in kind.fields) {
        for (final item in record.items) {
          if (item.name == field.label || item.rawName == field.label) {
            _controllers[field.key]!.text = item.valueNum != null
                ? formatNumber(item.valueNum!)
                : (item.valueText ?? '');
            break;
          }
        }
      }
    } else {
      final now = DateTime.now();
      _dateController.text = formatDateOnlyDate(now);
      String two(int value) => value.toString().padLeft(2, '0');
      _timeController.text = '${two(now.hour)}:${two(now.minute)}';
      final prefill = widget.prefill;
      if (prefill != null) {
        final kindId = prefill.dailyKind;
        if (kindId != null &&
            dailyMeasureKinds.any((kind) => kind.id == kindId)) {
          _kindId = kindId;
        }
        prefill.values.forEach((key, value) {
          final controller = _controllers[key];
          if (controller != null) controller.text = value;
        });
        _notesController.text = prefill.note ?? '';
      }
    }

    if (!mounted) return;
    setState(() => _initialized = true);
    unawaited(_loadMetrics());
  }

  String _detectKind(HealthRecord record) {
    for (final kind in dailyMeasureKinds) {
      final matched = record.items.any(
        (item) => kind.fields.any(
          (field) => item.name == field.label || item.rawName == field.label,
        ),
      );
      if (matched) return kind.id;
    }
    return dailyMeasureKinds.first.id;
  }

  Future<void> _loadMetrics() async {
    final codes = [
      for (final kind in dailyMeasureKinds)
        for (final field in kind.fields) field.metricCode,
    ];
    final repository = ref.read(metricsRepositoryProvider);
    try {
      final metrics = await Future.wait(
        codes.map(repository.findByCode),
      );
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < codes.length; i++) {
          final metric = metrics[i];
          if (metric != null) _metricCache[codes[i]] = metric;
        }
      });
    } catch (_) {
      // 词典加载失败时仍可手动录入（不带参考范围与异常标记）
    }
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'kind': _kindId,
      'occurredAt': _dateController.text.trim(),
      'time': _timeController.text.trim(),
      'notes': _notesController.text.trim(),
      'values': {
        for (final entry in _controllers.entries)
          entry.key: entry.value.text.trim(),
      },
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

  RecordItemDraft _draftFor(DailyMeasureField field) {
    final info = _memberInfo();
    final metric = _metricCache[field.metricCode];
    final draft = metric != null
        ? RecordItemDraft.fromMetric(
            metric,
            memberGender: info.gender,
            memberBirthDate: info.birthDate,
          )
        : RecordItemDraft(
            name: field.label,
            rawName: field.label,
            unit: field.unit,
            memberGender: info.gender,
            memberBirthDate: info.birthDate,
          );
    draft.valueText = _controllers[field.key]!.text.trim();
    return draft;
  }

  Map<String, dynamic> _recordItemToPayload(RecordItem item) {
    final payload = <String, dynamic>{
      'name': item.name,
      if (item.metricId != null) 'metricId': item.metricId,
      if (item.rawName != null && item.rawName!.trim().isNotEmpty)
        'rawName': item.rawName!.trim(),
      if (item.category != null && item.category!.trim().isNotEmpty)
        'category': item.category!.trim(),
      'valueNum': ?item.valueNum,
      if (item.valueText != null && item.valueText!.trim().isNotEmpty)
        'valueText': item.valueText!.trim(),
      if (item.unit != null && item.unit!.trim().isNotEmpty)
        'unit': item.unit!.trim(),
      'refMin': ?item.refMin,
      'refMax': ?item.refMax,
      if (item.refText != null && item.refText!.trim().isNotEmpty)
        'refText': item.refText!.trim(),
    };
    return payload;
  }

  /// 构建指标项列表；非数字输入抛 [FormatException]（message 面向用户）
  List<Map<String, dynamic>> _buildItemsPayload() {
    final kind = _currentKind;
    final items = <Map<String, dynamic>>[];
    for (final field in kind.fields) {
      final text = _controllers[field.key]!.text.trim();
      if (text.isEmpty) continue;
      if (double.tryParse(text) == null) {
        throw FormatException('「${field.label}」请输入数字');
      }
      items.add(_draftFor(field).toPayload());
    }
    // 编辑时保留不属于当前测量类型的原指标项（如切换了测量类型）
    final original = widget.initialRecord?.items ?? const <RecordItem>[];
    for (final item in original) {
      final matched = kind.fields.any(
        (field) => item.name == field.label || item.rawName == field.label,
      );
      if (!matched) items.add(_recordItemToPayload(item));
    }
    return items;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final dateText = _dateController.text.trim();
    final timeText = _timeController.text.trim();
    if (parseDateOnlyText(dateText) == null) {
      _showMessage('日期格式应为 YYYY-MM-DD');
      return;
    }
    final timeMatch = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(timeText);
    if (timeMatch == null) {
      _showMessage('时间格式应为 HH:mm');
      return;
    }

    List<Map<String, dynamic>> items;
    try {
      items = _buildItemsPayload();
    } on FormatException catch (error) {
      _showMessage(error.message);
      return;
    }
    if (items.isEmpty) {
      _showMessage('请至少填写一项测量值');
      return;
    }
    FocusScope.of(context).unfocus();

    final date = parseDateOnlyText(dateText)!;
    final hour = int.parse(timeMatch.group(1)!);
    final minute = int.parse(timeMatch.group(2)!);
    final occurredAt = DateTime(
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    ).toUtc().toIso8601String();
    final notes = _notesController.text.trim();
    final controller =
        ref.read(recordsControllerProvider(widget.memberId).notifier);

    setState(() => _submitting = true);
    try {
      if (widget.recordId == null) {
        await controller.create(
          type: RecordTypes.dailyMeasure,
          occurredAt: occurredAt,
          notes: notes.isEmpty ? null : notes,
          items: items,
        );
      } else {
        await controller.update(widget.recordId!, {
          'occurredAt': occurredAt,
          'notes': notes.isEmpty ? null : notes,
          'items': items,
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
        title: const Text('删除日常测量'),
        content: const Text('确定删除这条日常测量记录吗？'),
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

  Widget _buildField(DailyMeasureField field) {
    final theme = Theme.of(context);
    final draft = _draftFor(field);
    final refs = draft.effectiveReference;
    final flag = draft.flag;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            key: Key('daily_value_${field.key}'),
            controller: _controllers[field.key],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '${field.label}（${field.unit}）',
              hintText: field.hint,
              suffixText: field.unit,
            ),
            onChanged: (_) {
              setState(() {});
              _onFieldChanged();
            },
          ),
          if (!refs.isEmpty || flag != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      refs.isEmpty
                          ? ''
                          : '参考范围 ${refs.display} ${field.unit}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  RecordFlagChip(flag: flag),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.recordId == null ? '新增日常测量' : '编辑日常测量';
    final kind = _currentKind;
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
                    Text(
                      '测量类型',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final kind in dailyMeasureKinds)
                          ChoiceChip(
                            key: Key('daily_type_${kind.id}'),
                            avatar: Icon(kind.icon, size: 18),
                            label: Text(kind.label),
                            selected: kind.id == _kindId,
                            onSelected: (_) {
                              setState(() => _kindId = kind.id);
                              _onFieldChanged();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    for (final field in kind.fields) _buildField(field),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const Key('daily_date_field'),
                            controller: _dateController,
                            maxLength: 10,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: '测量日期',
                              hintText: 'YYYY-MM-DD',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: const Key('daily_time_field'),
                            controller: _timeController,
                            maxLength: 5,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: '测量时间',
                              hintText: 'HH:mm',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: const Key('daily_notes_field'),
                      controller: _notesController,
                      maxLength: 2000,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '备注（选填）',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('daily_save_button'),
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
