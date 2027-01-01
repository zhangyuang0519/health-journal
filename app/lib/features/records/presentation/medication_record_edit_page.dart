import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../members/data/health_items_repository.dart';
import '../../members/domain/date_only.dart';
import '../../members/domain/health_item.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';

/// 新增 / 编辑用药记录（药名、剂量、频次、起止日期、备注）。
/// 新增时可勾选同时记入健康档案的「长期用药」。
class MedicationRecordEditPage extends ConsumerStatefulWidget {
  const MedicationRecordEditPage({
    super.key,
    required this.memberId,
    this.recordId,
    this.initialRecord,
  });

  final String memberId;
  final String? recordId;
  final HealthRecord? initialRecord;

  @override
  ConsumerState<MedicationRecordEditPage> createState() =>
      _MedicationRecordEditPageState();
}

class _MedicationRecordEditPageState
    extends ConsumerState<MedicationRecordEditPage> {
  final _nameController = TextEditingController();
  final _doseController = TextEditingController();
  final _frequencyController = TextEditingController();
  final _startController = TextEditingController();
  final _endController = TextEditingController();
  final _notesController = TextEditingController();

  late final String _draftKey;
  bool _initialized = false;
  bool _submitting = false;
  bool _addToArchive = false;

  @override
  void initState() {
    super.initState();
    _draftKey =
        'record_draft:${widget.memberId}:${RecordTypes.medication}:${widget.recordId ?? 'new'}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _doseController.dispose();
    _frequencyController.dispose();
    _startController.dispose();
    _endController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _initForm() async {
    if (_initialized) return;
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;
    if (draft != null) {
      _nameController.text = draft['drugName'] as String? ?? '';
      _doseController.text = draft['dose'] as String? ?? '';
      _frequencyController.text = draft['frequency'] as String? ?? '';
      _startController.text = draft['startAt'] as String? ?? '';
      _endController.text = draft['endAt'] as String? ?? '';
      _notesController.text = draft['notes'] as String? ?? '';
      _addToArchive = draft['addToArchive'] == true;
    } else if (widget.initialRecord != null) {
      final record = widget.initialRecord!;
      _nameController.text = record.extraString('drugName') ?? record.title ?? '';
      _doseController.text = record.extraString('dose') ?? '';
      _frequencyController.text = record.extraString('frequency') ?? '';
      _startController.text =
          record.extraString('startAt') ?? formatRecordDateOnly(record.occurredAt);
      _endController.text = record.extraString('endAt') ?? '';
      _notesController.text = record.notes ?? '';
    } else {
      _startController.text = formatDateOnlyDate(DateTime.now());
    }
    if (!mounted) return;
    setState(() => _initialized = true);
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'drugName': _nameController.text.trim(),
      'dose': _doseController.text.trim(),
      'frequency': _frequencyController.text.trim(),
      'startAt': _startController.text.trim(),
      'endAt': _endController.text.trim(),
      'notes': _notesController.text.trim(),
      'addToArchive': _addToArchive,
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
    final drugName = _nameController.text.trim();
    if (drugName.isEmpty) {
      _showMessage('请填写药品名称');
      return;
    }
    final startAt = _startController.text.trim();
    if (parseDateOnlyText(startAt) == null) {
      _showMessage('开始日期格式应为 YYYY-MM-DD');
      return;
    }
    final endAt = _nonEmpty(_endController);
    if (endAt != null) {
      if (parseDateOnlyText(endAt) == null) {
        _showMessage('结束日期格式应为 YYYY-MM-DD');
        return;
      }
      if (endAt.compareTo(startAt) < 0) {
        _showMessage('结束日期不能早于开始日期');
        return;
      }
    }
    FocusScope.of(context).unfocus();

    final dose = _nonEmpty(_doseController);
    final frequency = _nonEmpty(_frequencyController);
    final notes = _nonEmpty(_notesController);
    final extra = <String, dynamic>{
      'drugName': drugName,
      'dose': ?dose,
      'frequency': ?frequency,
      'startAt': startAt,
      'endAt': ?endAt,
    };
    final controller =
        ref.read(recordsControllerProvider(widget.memberId).notifier);
    final messenger = ScaffoldMessenger.of(context);
    final shouldArchive = widget.recordId == null && _addToArchive;

    setState(() => _submitting = true);
    try {
      if (widget.recordId == null) {
        await controller.create(
          type: RecordTypes.medication,
          title: drugName,
          occurredAt: startAt,
          notes: notes,
          extra: extra,
        );
        if (shouldArchive) {
          try {
            await ref.read(healthItemsRepositoryProvider).createHealthItem(
                  widget.memberId,
                  type: HealthItemTypes.medication,
                  name: drugName,
                  detail: <String, dynamic>{
                    'dose': ?dose,
                    'frequency': ?frequency,
                    'note': ?notes,
                  },
                  notedAt: startAt,
                );
          } catch (_) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('记录已保存，但记入健康档案失败，请到档案中手动添加'),
                ),
              );
          }
        }
      } else {
        await controller.update(widget.recordId!, {
          'title': drugName,
          'occurredAt': startAt,
          'notes': notes,
          'extra': extra,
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
        title: const Text('删除用药记录'),
        content: const Text('确定删除这条用药记录吗？'),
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
    final title = widget.recordId == null ? '新增用药记录' : '编辑用药记录';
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
                      key: const Key('medication_name_field'),
                      controller: _nameController,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: '药品名称',
                        hintText: '例如：氨氯地平',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('medication_dose_field'),
                      controller: _doseController,
                      maxLength: 64,
                      decoration: const InputDecoration(
                        labelText: '剂量（选填）',
                        hintText: '按医嘱记录，例如：5mg',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('medication_frequency_field'),
                      controller: _frequencyController,
                      maxLength: 64,
                      decoration: const InputDecoration(
                        labelText: '频次（选填）',
                        hintText: '例如：每日一次',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const Key('medication_start_field'),
                            controller: _startController,
                            maxLength: 10,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: '开始日期',
                              hintText: 'YYYY-MM-DD',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: const Key('medication_end_field'),
                            controller: _endController,
                            maxLength: 10,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: '结束日期（选填）',
                              hintText: 'YYYY-MM-DD',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('medication_notes_field'),
                      controller: _notesController,
                      maxLength: 2000,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '备注（选填）',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    if (widget.recordId == null)
                      SwitchListTile(
                        key: const Key('medication_archive_switch'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('同时记入健康档案的长期用药'),
                        subtitle: const Text('方便健康助手了解正在使用的药物'),
                        value: _addToArchive,
                        onChanged: (value) {
                          setState(() => _addToArchive = value);
                          _onFieldChanged();
                        },
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('medication_save_button'),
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
