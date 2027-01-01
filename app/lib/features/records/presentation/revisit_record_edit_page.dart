import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../members/domain/date_only.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';

/// 新增 / 编辑复诊提醒（复查日期、提醒日期、复查内容、备注）。
class RevisitRecordEditPage extends ConsumerStatefulWidget {
  const RevisitRecordEditPage({
    super.key,
    required this.memberId,
    this.recordId,
    this.initialRecord,
  });

  final String memberId;
  final String? recordId;
  final HealthRecord? initialRecord;

  @override
  ConsumerState<RevisitRecordEditPage> createState() =>
      _RevisitRecordEditPageState();
}

class _RevisitRecordEditPageState
    extends ConsumerState<RevisitRecordEditPage> {
  final _titleController = TextEditingController();
  final _dateController = TextEditingController();
  final _remindController = TextEditingController();
  final _notesController = TextEditingController();

  late final String _draftKey;
  bool _initialized = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey =
        'record_draft:${widget.memberId}:${RecordTypes.revisit}:${widget.recordId ?? 'new'}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    _dateController.dispose();
    _remindController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _initForm() async {
    if (_initialized) return;
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;
    if (draft != null) {
      _titleController.text = draft['title'] as String? ?? '';
      _dateController.text = draft['occurredAt'] as String? ?? '';
      _remindController.text = draft['remindAt'] as String? ?? '';
      _notesController.text = draft['notes'] as String? ?? '';
    } else if (widget.initialRecord != null) {
      final record = widget.initialRecord!;
      _titleController.text = record.title ?? '';
      _dateController.text = formatRecordDateOnly(record.occurredAt);
      _remindController.text = record.extraString('remindAt') ?? '';
      _notesController.text = record.notes ?? '';
    } else {
      _dateController.text = formatDateOnlyDate(DateTime.now());
    }
    if (!mounted) return;
    setState(() => _initialized = true);
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'title': _titleController.text.trim(),
      'occurredAt': _dateController.text.trim(),
      'remindAt': _remindController.text.trim(),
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
      _showMessage('复查日期格式应为 YYYY-MM-DD');
      return;
    }
    final remindAt = _nonEmpty(_remindController);
    if (remindAt != null && parseDateOnlyText(remindAt) == null) {
      _showMessage('提醒日期格式应为 YYYY-MM-DD');
      return;
    }
    FocusScope.of(context).unfocus();

    final title = _nonEmpty(_titleController);
    final notes = _nonEmpty(_notesController);
    final extra = <String, dynamic>{'remindAt': ?remindAt};
    final controller =
        ref.read(recordsControllerProvider(widget.memberId).notifier);

    setState(() => _submitting = true);
    try {
      if (widget.recordId == null) {
        await controller.create(
          type: RecordTypes.revisit,
          title: title,
          occurredAt: dateText,
          notes: notes,
          extra: extra.isEmpty ? null : extra,
        );
      } else {
        await controller.update(widget.recordId!, {
          'title': title,
          'occurredAt': dateText,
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
        title: const Text('删除复诊提醒'),
        content: const Text('确定删除这条复诊提醒吗？'),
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
    final title = widget.recordId == null ? '新增复诊提醒' : '编辑复诊提醒';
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
                      key: const Key('revisit_title_field'),
                      controller: _titleController,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: '复查内容（选填）',
                        hintText: '例如：心内科复查',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('revisit_date_field'),
                      controller: _dateController,
                      maxLength: 10,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: '复查日期',
                        hintText: 'YYYY-MM-DD',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('revisit_remind_field'),
                      controller: _remindController,
                      maxLength: 10,
                      keyboardType: TextInputType.datetime,
                      decoration: const InputDecoration(
                        labelText: '提醒日期（选填）',
                        hintText: 'YYYY-MM-DD，例如提前一天提醒',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const Key('revisit_notes_field'),
                      controller: _notesController,
                      maxLength: 2000,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '备注（选填）',
                        hintText: '例如：带上之前的检查报告',
                        counterText: '',
                      ),
                      onChanged: (_) => _onFieldChanged(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      key: const Key('revisit_save_button'),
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
