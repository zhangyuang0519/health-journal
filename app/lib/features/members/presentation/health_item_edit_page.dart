import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../application/health_items_controller.dart';
import '../domain/date_only.dart';
import '../domain/health_item.dart';

/// 新增 / 编辑健康档案项（按类型展示不同详情字段，草稿自动保存）。
class HealthItemEditPage extends ConsumerStatefulWidget {
  const HealthItemEditPage({
    super.key,
    required this.memberId,
    this.itemId,
    this.initialType,
  });

  final String memberId;
  final String? itemId;
  final int? initialType;

  @override
  ConsumerState<HealthItemEditPage> createState() => _HealthItemEditPageState();
}

class _HealthItemEditPageState extends ConsumerState<HealthItemEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _reactionController = TextEditingController();
  final _doseController = TextEditingController();
  final _frequencyController = TextEditingController();
  final _hospitalController = TextEditingController();
  final _relationController = TextEditingController();
  final _noteController = TextEditingController();
  final _dateController = TextEditingController();

  late final String _draftKey;
  int _type = HealthItemTypes.allergy;
  bool _active = true;
  bool _initialized = false;
  bool _notFound = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey = widget.itemId == null
        ? 'health_item_draft:${widget.memberId}:new'
        : 'health_item_draft:${widget.memberId}:${widget.itemId}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _reactionController.dispose();
    _doseController.dispose();
    _frequencyController.dispose();
    _hospitalController.dispose();
    _relationController.dispose();
    _noteController.dispose();
    _dateController.dispose();
    super.dispose();
  }

  static String _detailValue(Map<String, dynamic>? detail, String key) {
    final value = detail?[key];
    return value is String ? value : '';
  }

  Future<HealthItem?> _findItem() async {
    final itemId = widget.itemId;
    if (itemId == null) return null;
    final provider = healthItemsControllerProvider(widget.memberId);
    HealthItem? findIn(List<HealthItem> items) {
      for (final item in items) {
        if (item.id == itemId) return item;
      }
      return null;
    }

    var found = findIn(ref.read(provider).items);
    if (found != null) return found;
    await ref.read(provider.notifier).load();
    if (!mounted) return null;
    found = findIn(ref.read(provider).items);
    return found;
  }

  Future<void> _initForm() async {
    if (_initialized) return;

    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;

    if (draft != null) {
      _type = (draft['type'] as num?)?.toInt() ?? HealthItemTypes.allergy;
      _nameController.text = draft['name'] as String? ?? '';
      _reactionController.text = draft['reaction'] as String? ?? '';
      _doseController.text = draft['dose'] as String? ?? '';
      _frequencyController.text = draft['frequency'] as String? ?? '';
      _hospitalController.text = draft['hospital'] as String? ?? '';
      _relationController.text = draft['relation'] as String? ?? '';
      _noteController.text = draft['note'] as String? ?? '';
      _dateController.text = draft['notedAt'] as String? ?? '';
      _active = draft['active'] != false;
    } else if (widget.itemId != null) {
      final item = await _findItem();
      if (!mounted) return;
      if (item == null) {
        setState(() {
          _notFound = true;
          _initialized = true;
        });
        return;
      }
      _type = item.type;
      _nameController.text = item.name;
      _reactionController.text = _detailValue(item.detail, 'reaction');
      _doseController.text = _detailValue(item.detail, 'dose');
      _frequencyController.text = _detailValue(item.detail, 'frequency');
      _hospitalController.text = _detailValue(item.detail, 'hospital');
      _relationController.text = _detailValue(item.detail, 'relation');
      _noteController.text = _detailValue(item.detail, 'note');
      _dateController.text = item.notedAt ?? '';
      _active = item.isActive;
    } else {
      final initial = widget.initialType;
      _type = initial != null && HealthItemTypes.all.contains(initial)
          ? initial
          : HealthItemTypes.allergy;
    }

    if (!mounted) return;
    setState(() => _initialized = true);
  }

  Future<void> _saveDraft() async {
    await ref.read(localStoreProvider).setJson(_draftKey, {
      'type': _type,
      'name': _nameController.text.trim(),
      'reaction': _reactionController.text.trim(),
      'dose': _doseController.text.trim(),
      'frequency': _frequencyController.text.trim(),
      'hospital': _hospitalController.text.trim(),
      'relation': _relationController.text.trim(),
      'note': _noteController.text.trim(),
      'notedAt': _dateController.text.trim(),
      'active': _active,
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

  String? _validateDate(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    if (parseDateOnlyText(text) == null) {
      return '请输入正确日期（YYYY-MM-DD）';
    }
    return null;
  }

  Map<String, dynamic>? _buildDetail() {
    final detail = <String, dynamic>{};
    void put(String key, String value) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) detail[key] = trimmed;
    }

    switch (_type) {
      case HealthItemTypes.allergy:
        put('reaction', _reactionController.text);
      case HealthItemTypes.medication:
        put('dose', _doseController.text);
        put('frequency', _frequencyController.text);
      case HealthItemTypes.surgery:
        put('hospital', _hospitalController.text);
      case HealthItemTypes.vaccine:
        put('dose', _doseController.text);
      case HealthItemTypes.familyHistory:
        put('relation', _relationController.text);
    }
    put('note', _noteController.text);
    return detail.isEmpty ? null : detail;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final name = _nameController.text.trim();
    final detail = _buildDetail();
    final dateText = _dateController.text.trim();
    final notedAt = dateText.isEmpty ? null : dateText;
    final status = _active ? 1 : 0;
    final controller =
        ref.read(healthItemsControllerProvider(widget.memberId).notifier);

    setState(() => _submitting = true);
    try {
      if (widget.itemId == null) {
        await controller.create(
          type: _type,
          name: name,
          detail: detail,
          status: status,
          notedAt: notedAt,
        );
      } else {
        await controller.update(
          widget.itemId!,
          type: _type,
          name: name,
          detail: detail,
          status: status,
          notedAt: notedAt,
        );
      }
      await ref.read(localStoreProvider).remove(_draftKey);
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/members/${widget.memberId}/profile');
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  List<Widget> _buildTypeSpecificFields() {
    switch (_type) {
      case HealthItemTypes.allergy:
        return [
          TextFormField(
            key: const Key('health_item_reaction_field'),
            controller: _reactionController,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '过敏反应（选填）',
              hintText: '例如：皮疹、呼吸困难',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
        ];
      case HealthItemTypes.medication:
        return [
          TextFormField(
            key: const Key('health_item_dose_field'),
            controller: _doseController,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '剂量（选填）',
              hintText: '例如：5mg、0.5g',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('health_item_frequency_field'),
            controller: _frequencyController,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '用法频次（选填）',
              hintText: '例如：每日一次',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
        ];
      case HealthItemTypes.surgery:
        return [
          TextFormField(
            key: const Key('health_item_hospital_field'),
            controller: _hospitalController,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '医院（选填）',
              hintText: '例如：市第一人民医院',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
        ];
      case HealthItemTypes.vaccine:
        return [
          TextFormField(
            key: const Key('health_item_dose_field'),
            controller: _doseController,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '剂次（选填）',
              hintText: '例如：第 2 针',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
        ];
      case HealthItemTypes.familyHistory:
        return [
          TextFormField(
            key: const Key('health_item_relation_field'),
            controller: _relationController,
            maxLength: 32,
            decoration: const InputDecoration(
              labelText: '亲属关系（选填）',
              hintText: '例如：父亲、母亲',
              counterText: '',
            ),
            onChanged: (_) => _onFieldChanged(),
          ),
          const SizedBox(height: 12),
        ];
      default:
        return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.itemId == null
        ? '新增${HealthItemTypes.label(_type)}'
        : '编辑${HealthItemTypes.label(_type)}';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _notFound
          ? const Center(child: Text('健康档案项不存在或已被删除'))
          : !_initialized
              ? const Center(child: CircularProgressIndicator())
              : SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<int>(
                            key: const Key('health_item_type_field'),
                            initialValue: _type,
                            decoration: const InputDecoration(labelText: '类型'),
                            items: [
                              for (final type in HealthItemTypes.all)
                                DropdownMenuItem(
                                  value: type,
                                  child: Text(HealthItemTypes.label(type)),
                                ),
                            ],
                            onChanged: (value) {
                              if (value == null) return;
                              setState(() => _type = value);
                              unawaited(_saveDraft());
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('health_item_name_field'),
                            controller: _nameController,
                            maxLength: 128,
                            decoration: InputDecoration(
                              labelText: HealthItemTypes.nameLabel(_type),
                              hintText: HealthItemTypes.nameHint(_type),
                              counterText: '',
                            ),
                            validator: (value) =>
                                (value?.trim().isNotEmpty ?? false)
                                    ? null
                                    : '请输入${HealthItemTypes.nameLabel(_type)}',
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 12),
                          ..._buildTypeSpecificFields(),
                          TextFormField(
                            key: const Key('health_item_date_field'),
                            controller: _dateController,
                            maxLength: 10,
                            keyboardType: TextInputType.datetime,
                            decoration: const InputDecoration(
                              labelText: '日期（选填）',
                              hintText: '例如：2024-06-01',
                              counterText: '',
                              helperText: '接种、手术或确诊日期，格式 YYYY-MM-DD',
                            ),
                            validator: _validateDate,
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('health_item_note_field'),
                            controller: _noteController,
                            maxLength: 200,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: '备注（选填）',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          SwitchListTile(
                            key: const Key('health_item_status_switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('当前有效 / 持续中'),
                            subtitle: const Text('关闭表示已结束或停用'),
                            value: _active,
                            onChanged: (value) {
                              setState(() => _active = value);
                              unawaited(_saveDraft());
                            },
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            key: const Key('health_item_save_button'),
                            onPressed: _submitting ? null : _submit,
                            child: _submitting
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('保存'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
    );
  }
}
