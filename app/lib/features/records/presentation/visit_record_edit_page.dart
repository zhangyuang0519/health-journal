import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../members/domain/date_only.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';

/// 新增 / 编辑就诊记录（时间、医院、科室、医生、医生记录原文、处方、费用、备注）。
class VisitRecordEditPage extends ConsumerStatefulWidget {
  const VisitRecordEditPage({
    super.key,
    required this.memberId,
    this.recordId,
    this.initialRecord,
  });

  final String memberId;
  final String? recordId;
  final HealthRecord? initialRecord;

  @override
  ConsumerState<VisitRecordEditPage> createState() =>
      _VisitRecordEditPageState();
}

class _VisitRecordEditPageState extends ConsumerState<VisitRecordEditPage> {
  final _dateController = TextEditingController();
  final _facilityController = TextEditingController();
  final _departmentController = TextEditingController();
  final _doctorController = TextEditingController();
  final _diagnosisController = TextEditingController();
  final _prescriptionController = TextEditingController();
  final _feeController = TextEditingController();
  final _notesController = TextEditingController();

  late final String _draftKey;
  bool _initialized = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey =
        'record_draft:${widget.memberId}:${RecordTypes.visit}:${widget.recordId ?? 'new'}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _dateController.dispose();
    _facilityController.dispose();
    _departmentController.dispose();
    _doctorController.dispose();
    _diagnosisController.dispose();
    _prescriptionController.dispose();
    _feeController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _initForm() async {
    if (_initialized) return;
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;
    if (draft != null) {
      _dateController.text = draft['occurredAt'] as String? ?? '';
      _facilityController.text = draft['facility'] as String? ?? '';
      _departmentController.text = draft['department'] as String? ?? '';
      _doctorController.text = draft['doctor'] as String? ?? '';
      _diagnosisController.text = draft['diagnosis'] as String? ?? '';
      _prescriptionController.text = draft['prescription'] as String? ?? '';
      _feeController.text = draft['fee'] as String? ?? '';
      _notesController.text = draft['notes'] as String? ?? '';
    } else if (widget.initialRecord != null) {
      final record = widget.initialRecord!;
      _dateController.text = formatRecordDateOnly(record.occurredAt);
      _facilityController.text = record.facility ?? '';
      _departmentController.text = record.department ?? '';
      _doctorController.text = record.doctor ?? '';
      _diagnosisController.text = record.diagnosis ?? '';
      _prescriptionController.text =
          record.extraString('prescription') ?? '';
      _feeController.text = record.extraString('fee') ?? '';
      _notesController.text = record.notes ?? '';
    } else {
      _dateController.text = formatDateOnlyDate(DateTime.now());
    }
    if (!mounted) return;
    setState(() => _initialized = true);
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'occurredAt': _dateController.text.trim(),
      'facility': _facilityController.text.trim(),
      'department': _departmentController.text.trim(),
      'doctor': _doctorController.text.trim(),
      'diagnosis': _diagnosisController.text.trim(),
      'prescription': _prescriptionController.text.trim(),
      'fee': _feeController.text.trim(),
      'notes': _notesController.text.trim(),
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

  String? _nonEmpty(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final dateText = _dateController.text.trim();
    if (parseDateOnlyText(dateText) == null) {
      _showMessage('日期格式应为 YYYY-MM-DD');
      return;
    }
    final facility = _nonEmpty(_facilityController);
    final department = _nonEmpty(_departmentController);
    final doctor = _nonEmpty(_doctorController);
    final diagnosis = _nonEmpty(_diagnosisController);
    final prescription = _nonEmpty(_prescriptionController);
    final fee = _nonEmpty(_feeController);
    final notes = _nonEmpty(_notesController);
    if (facility == null &&
        department == null &&
        doctor == null &&
        diagnosis == null &&
        prescription == null &&
        fee == null &&
        notes == null) {
      _showMessage('请至少填写医院、科室、医生或医生记录中的一项');
      return;
    }
    FocusScope.of(context).unfocus();

    final extra = <String, dynamic>{
      'prescription': ?prescription,
      'fee': ?fee,
    };
    final controller =
        ref.read(recordsControllerProvider(widget.memberId).notifier);

    setState(() => _submitting = true);
    try {
      if (widget.recordId == null) {
        await controller.create(
          type: RecordTypes.visit,
          occurredAt: dateText,
          facility: facility,
          department: department,
          doctor: doctor,
          diagnosis: diagnosis,
          notes: notes,
          extra: extra.isEmpty ? null : extra,
        );
      } else {
        await controller.update(widget.recordId!, {
          'occurredAt': dateText,
          'facility': facility,
          'department': department,
          'doctor': doctor,
          'diagnosis': diagnosis,
          'notes': notes,
          'extra': extra.isEmpty ? null : extra,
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
        title: const Text('删除就诊记录'),
        content: const Text('确定删除这条就诊记录吗？'),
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

  @override
  Widget build(BuildContext context) {
    final title = widget.recordId == null ? '新增就诊记录' : '编辑就诊记录';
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
                      key: const Key('visit_date_field'),
                      controller: _dateController,
                      maxLength: 10,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: '就诊日期',
                        hintText: 'YYYY-MM-DD',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_facility_field'),
                      controller: _facilityController,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: '医院（选填）',
                        hintText: '例如：市第一人民医院',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_department_field'),
                      controller: _departmentController,
                      maxLength: 64,
                      decoration: const InputDecoration(
                        labelText: '科室（选填）',
                        hintText: '例如：心内科',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_doctor_field'),
                      controller: _doctorController,
                      maxLength: 64,
                      decoration: const InputDecoration(
                        labelText: '医生（选填）',
                        hintText: '例如：李医生',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_diagnosis_field'),
                      controller: _diagnosisController,
                      maxLength: 2000,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '医生记录（原文，选填）',
                        hintText: '把医生写的就诊结论照实记下来',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_prescription_field'),
                      controller: _prescriptionController,
                      maxLength: 2000,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '处方（选填）',
                        hintText: '医生开的药品或处置，按原样记录',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_fee_field'),
                      controller: _feeController,
                      maxLength: 32,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '费用（元，选填）',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('visit_notes_field'),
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
                      key: const Key('visit_save_button'),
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
