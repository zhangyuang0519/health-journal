import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../../members/application/members_controller.dart';
import '../../members/domain/date_only.dart';
import '../application/records_controller.dart';
import '../data/ocr_repository.dart';
import '../domain/metric.dart';
import '../domain/ocr_task.dart';
import '../domain/record.dart';
import '../domain/record_item_draft.dart';
import 'metric_search_sheet.dart';
import 'record_ui.dart';

class _OcrEditableItem {
  _OcrEditableItem({
    required this.uid,
    required this.draft,
    required this.confidence,
  });

  final int uid;
  final RecordItemDraft draft;
  final double confidence;

  bool get isLow => confidence < ocrLowConfidenceThreshold;
}

/// 识别结果确认页：轮询任务 → 展示结构化结果（低置信度高亮）→ 用户核对修改 → 保存入库。
/// 识别结果永远不自动入库，必须经本页确认后 POST /records（source=1）。
class OcrConfirmPage extends ConsumerStatefulWidget {
  const OcrConfirmPage({super.key, required this.taskId});

  final String taskId;

  @override
  ConsumerState<OcrConfirmPage> createState() => _OcrConfirmPageState();
}

class _OcrConfirmPageState extends ConsumerState<OcrConfirmPage> {
  final _title = TextEditingController();
  final _facility = TextEditingController();
  final _department = TextEditingController();
  final _doctor = TextEditingController();
  final _diagnosis = TextEditingController();
  final _notes = TextEditingController();
  final _prescription = TextEditingController();
  final _fee = TextEditingController();
  final _date = TextEditingController();
  final List<_OcrEditableItem> _items = [];
  int _nextUid = 1;

  bool _loading = true;
  bool _submitting = false;
  String? _error;
  OcrTaskResult? _result;
  int _recordType = OcrRecordTypes.checkup;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startPolling();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _facility.dispose();
    _department.dispose();
    _doctor.dispose();
    _diagnosis.dispose();
    _notes.dispose();
    _prescription.dispose();
    _fee.dispose();
    _date.dispose();
    super.dispose();
  }

  ({int gender, String? birthDate}) _memberInfo() {
    final memberId = ref.read(currentMemberProvider)?.id;
    final state = ref.read(membersControllerProvider);
    for (final member in state.members) {
      if (member.id == memberId) {
        return (gender: member.gender, birthDate: member.birthDate);
      }
    }
    return (gender: 0, birthDate: null);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startPolling() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final repository = ref.read(ocrRepositoryProvider);
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (mounted && _loading) {
      OcrTask task;
      try {
        task = await repository.fetchTask(widget.taskId);
      } on ApiException catch (error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = error.message;
        });
        return;
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = '查询识别结果失败，请稍后重试';
        });
        return;
      }
      if (!mounted) return;
      if (task.isSuccess && task.result != null) {
        _applyResult(task.result!);
        return;
      }
      if (task.isFailed) {
        setState(() {
          _loading = false;
          _error = task.error ?? '识别失败，请重试或手动录入';
        });
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        setState(() {
          _loading = false;
          _error = '识别超时，请重试或返回手动录入';
        });
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
  }

  void _applyResult(OcrTaskResult result) {
    final info = _memberInfo();
    final nextItems = <_OcrEditableItem>[];
    var uid = 1;
    for (final item in result.items) {
      nextItems.add(
        _OcrEditableItem(
          uid: uid++,
          confidence: item.confidence,
          draft: RecordItemDraft(
            metricId: item.metricId,
            name: item.name,
            rawName: item.rawName ?? item.name,
            category: item.category ?? '',
            valueText: item.valueNum != null
                ? formatNumber(item.valueNum!)
                : (item.valueText ?? ''),
            unit: item.unit,
            refMin: item.refMin,
            refMax: item.refMax,
            refText: item.refText,
            memberGender: info.gender,
            memberBirthDate: info.birthDate,
          ),
        ),
      );
    }
    setState(() {
      _result = result;
      _loading = false;
      _recordType = result.recordType;
      _title.text = result.title ?? '';
      _facility.text = result.facility ?? '';
      _department.text = result.department ?? '';
      _doctor.text = result.doctor ?? '';
      _diagnosis.text = result.diagnosis ?? '';
      _notes.text = result.notes ?? '';
      _prescription.text = result.extraString('prescription') ?? '';
      _fee.text = result.extraString('fee') ?? '';
      _date.text =
          result.occurredAt ?? formatDateOnlyDate(DateTime.now());
      _nextUid = uid;
      _items
        ..clear()
        ..addAll(nextItems);
    });
  }

  Future<void> _pickMetric() async {
    final picked = await showMetricSearchSheet(context);
    if (!mounted || picked == null) return;
    final info = _memberInfo();
    RecordItemDraft? draft;
    if (picked is Metric) {
      draft = RecordItemDraft.fromMetric(
        picked,
        memberGender: info.gender,
        memberBirthDate: info.birthDate,
      );
    } else if (picked is String && picked.trim().isNotEmpty) {
      final name = picked.trim();
      draft = RecordItemDraft(
        name: name,
        rawName: name,
        memberGender: info.gender,
        memberBirthDate: info.birthDate,
      );
    }
    if (draft == null) return;
    setState(() {
      _items.add(
        _OcrEditableItem(uid: _nextUid++, draft: draft!, confidence: 1),
      );
    });
  }

  Future<void> _editItem(int index) async {
    final draft = _items[index].draft;
    final result = await showDialog<RecordItemEditResult>(
      context: context,
      builder: (_) => RecordItemEditDialog(draft: draft),
    );
    if (!mounted || result == null) return;
    setState(() {
      draft.applyEdit(
        name: result.name,
        unit: result.unit,
        refMin: result.refMin,
        refMax: result.refMax,
        refText: result.refText,
      );
    });
  }

  String? _nonEmpty(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _submit(String memberId) async {
    if (_submitting || _result == null) return;
    final dateText = _date.text.trim();
    if (parseDateOnlyText(dateText) == null) {
      _showMessage('日期格式应为 YYYY-MM-DD');
      return;
    }
    if (_recordType == OcrRecordTypes.checkup) {
      if (_items.isEmpty) {
        _showMessage('请至少保留一项指标');
        return;
      }
      for (final entry in _items) {
        if (!entry.draft.hasValue) {
          _showMessage('请填写「${entry.draft.name}」的数值或结果');
          return;
        }
      }
    }
    FocusScope.of(context).unfocus();

    final controller = ref.read(recordsControllerProvider(memberId).notifier);
    setState(() => _submitting = true);
    try {
      if (_recordType == OcrRecordTypes.visit) {
        final extra = <String, dynamic>{
          'prescription': ?_nonEmpty(_prescription),
          'fee': ?_nonEmpty(_fee),
        };
        await controller.create(
          type: RecordTypes.visit,
          source: 1,
          title: _nonEmpty(_title),
          occurredAt: dateText,
          facility: _nonEmpty(_facility),
          department: _nonEmpty(_department),
          doctor: _nonEmpty(_doctor),
          diagnosis: _nonEmpty(_diagnosis),
          notes: _nonEmpty(_notes),
          extra: extra.isEmpty ? null : extra,
        );
      } else {
        await controller.create(
          type: RecordTypes.checkup,
          source: 1,
          title: _nonEmpty(_title),
          occurredAt: dateText,
          facility: _nonEmpty(_facility),
          notes: _nonEmpty(_notes),
          items: _items.map((entry) => entry.draft.toPayload()).toList(),
        );
      }
      if (!mounted) return;
      context.go('/records');
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _valueOfField(String fieldKey) {
    switch (fieldKey) {
      case 'title':
        return _title.text;
      case 'occurredAt':
        return _date.text;
      case 'facility':
        return _facility.text;
      case 'department':
        return _department.text;
      case 'doctor':
        return _doctor.text;
      case 'diagnosis':
        return _diagnosis.text;
      case 'notes':
        return _notes.text;
      case 'extra.prescription':
        return _prescription.text;
      case 'extra.fee':
        return _fee.text;
      default:
        return '';
    }
  }

  bool _shouldHighlight(String fieldKey) {
    if (_result?.isLowConfidence(fieldKey) != true) return false;
    // 空字段（模型未识别到且为选填）不高亮，避免确认页满屏提示
    return _valueOfField(fieldKey).trim().isNotEmpty;
  }

  Widget _maybeHighlight({required String fieldKey, required Widget child}) {
    final low = _shouldHighlight(fieldKey);
    if (!low) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0x1AFFC107),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFFFB300)),
          ),
          padding: const EdgeInsets.all(8),
          child: child,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 4),
          child: Text(
            '置信度较低，请核对',
            key: Key('ocr_low_confidence_$fieldKey'),
            style: const TextStyle(color: Color(0xFFB26A00), fontSize: 12),
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }

  List<Widget> _buildCheckupFields(BuildContext context) {
    final theme = Theme.of(context);
    return [
      _maybeHighlight(
        fieldKey: 'title',
        child: TextFormField(
          key: const Key('ocr_title_field'),
          controller: _title,
          maxLength: 128,
          decoration: const InputDecoration(
            labelText: '报告名称（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'facility',
        child: TextFormField(
          key: const Key('ocr_facility_field'),
          controller: _facility,
          maxLength: 128,
          decoration: const InputDecoration(
            labelText: '体检机构（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'occurredAt',
        child: TextFormField(
          key: const Key('ocr_date_field'),
          controller: _date,
          maxLength: 10,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(
            labelText: '体检日期',
            hintText: 'YYYY-MM-DD',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text(
              '识别出的指标项（${_items.length}）',
              style: theme.textTheme.titleMedium,
            ),
          ),
          OutlinedButton.icon(
            key: const Key('ocr_add_item_button'),
            onPressed: _pickMetric,
            icon: const Icon(Icons.add),
            label: const Text('添加指标'),
          ),
        ],
      ),
      if (_items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text(
            '没有识别到指标，可点“添加指标”补录',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        )
      else
        for (var i = 0; i < _items.length; i++) _buildItemCard(context, i),
      const SizedBox(height: 16),
      _maybeHighlight(
        fieldKey: 'notes',
        child: TextFormField(
          key: const Key('ocr_notes_field'),
          controller: _notes,
          maxLength: 2000,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '备注（选填）',
            counterText: '',
          ),
        ),
      ),
    ];
  }

  Widget _buildItemCard(BuildContext context, int index) {
    final theme = Theme.of(context);
    final entry = _items[index];
    final draft = entry.draft;
    final refs = draft.effectiveReference;
    final low = entry.isLow;
    return Card(
      key: ValueKey('ocr_item_card_${entry.uid}'),
      color: low ? const Color(0xFFFFF8E1) : null,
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
                      if (low)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '置信度较低，请核对',
                            key: Key('ocr_item_low_confidence_$index'),
                            style: const TextStyle(
                              color: Color(0xFFB26A00),
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('ocr_item_edit_$index'),
                  tooltip: '编辑指标',
                  icon: const Icon(Icons.tune, size: 20),
                  onPressed: () => _editItem(index),
                ),
                IconButton(
                  key: Key('ocr_item_remove_$index'),
                  tooltip: '移除指标',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() => _items.removeAt(index)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: Key('ocr_item_value_$index'),
                    initialValue: draft.valueText,
                    decoration: InputDecoration(
                      labelText: '数值 / 结果',
                      isDense: true,
                      suffixText: draft.unit,
                    ),
                    onChanged: (value) {
                      setState(() => draft.valueText = value);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                RecordFlagChip(flag: draft.flag),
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

  List<Widget> _buildVisitFields() {
    return [
      _maybeHighlight(
        fieldKey: 'title',
        child: TextFormField(
          key: const Key('ocr_visit_title_field'),
          controller: _title,
          maxLength: 128,
          decoration: const InputDecoration(
            labelText: '标题（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'occurredAt',
        child: TextFormField(
          key: const Key('ocr_visit_date_field'),
          controller: _date,
          maxLength: 10,
          keyboardType: TextInputType.datetime,
          decoration: const InputDecoration(
            labelText: '就诊日期',
            hintText: 'YYYY-MM-DD',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'facility',
        child: TextFormField(
          key: const Key('ocr_visit_facility_field'),
          controller: _facility,
          maxLength: 128,
          decoration: const InputDecoration(
            labelText: '医院（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'department',
        child: TextFormField(
          key: const Key('ocr_visit_department_field'),
          controller: _department,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: '科室（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'doctor',
        child: TextFormField(
          key: const Key('ocr_visit_doctor_field'),
          controller: _doctor,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: '医生（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'diagnosis',
        child: TextFormField(
          key: const Key('ocr_visit_diagnosis_field'),
          controller: _diagnosis,
          maxLength: 2000,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: '医生记录（原文，选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'extra.prescription',
        child: TextFormField(
          key: const Key('ocr_visit_prescription_field'),
          controller: _prescription,
          maxLength: 2000,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '处方（选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'extra.fee',
        child: TextFormField(
          key: const Key('ocr_visit_fee_field'),
          controller: _fee,
          maxLength: 32,
          decoration: const InputDecoration(
            labelText: '费用（元，选填）',
            counterText: '',
          ),
        ),
      ),
      const SizedBox(height: 12),
      _maybeHighlight(
        fieldKey: 'notes',
        child: TextFormField(
          key: const Key('ocr_visit_notes_field'),
          controller: _notes,
          maxLength: 2000,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: '备注（选填）',
            counterText: '',
          ),
        ),
      ),
    ];
  }

  Widget _buildLoading() {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('正在识别，请稍候…', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '约 60 秒内完成，请勿退出',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('ocr_confirm_retry_button'),
              onPressed: _startPolling,
              child: const Text('重试'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              key: const Key('ocr_confirm_back_button'),
              onPressed: () => context.go('/records'),
              child: const Text('返回健康记录'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm(String memberId) {
    final result = _result!;
    final theme = Theme.of(context);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            key: const Key('ocr_confirm_notice'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '识别结果仅供参考，请核对无误后保存。黄色高亮为置信度较低的字段，请重点核对。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: const Color(0xFF7A4F00),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (result.recordType == OcrRecordTypes.visit)
            ..._buildVisitFields()
          else
            ..._buildCheckupFields(context),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('ocr_save_button'),
            onPressed: _submitting ? null : () => _submit(memberId),
            child: _submitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('确认保存'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(currentMemberProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('核对识别结果')),
      body: current == null
          ? const Center(child: Text('请先选择或添加健康成员'))
          : _loading || _result == null && _error == null
              ? _buildLoading()
              : _error != null
                  ? _buildError()
                  : _buildForm(current.id),
    );
  }
}
