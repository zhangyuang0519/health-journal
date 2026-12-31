import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../application/members_controller.dart';
import '../domain/date_only.dart';
import '../domain/member.dart';

/// 新建 / 编辑成员完整档案（步骤 10）：
/// 基本信息 + 紧急联系人（服务端加密）+ 草稿自动保存 + 儿童监护人确认弹窗。
class MemberEditPage extends ConsumerStatefulWidget {
  const MemberEditPage({super.key, this.memberId});

  final String? memberId;

  @override
  ConsumerState<MemberEditPage> createState() => _MemberEditPageState();
}

class _MemberEditPageState extends ConsumerState<MemberEditPage> {
  static final RegExp _phonePattern = RegExp(r'^1[3-9]\d{9}$');
  static final RegExp _oneDecimalPattern = RegExp(r'^\d+(\.\d)?$');

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _relationController = TextEditingController();
  final _birthDateController = TextEditingController();
  final _heightController = TextEditingController();
  final _weightController = TextEditingController();
  final _emergencyNameController = TextEditingController();
  final _emergencyPhoneController = TextEditingController();

  late final String _draftKey;
  int _gender = 0;
  int _bloodType = 0;
  bool _isManaged = false;
  Member? _original;
  bool _initialized = false;
  bool _notFound = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _draftKey = widget.memberId == null
        ? 'member_draft:new'
        : 'member_draft:${widget.memberId}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initForm());
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _relationController.dispose();
    _birthDateController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _emergencyNameController.dispose();
    _emergencyPhoneController.dispose();
    super.dispose();
  }

  Member? _findMember() {
    final id = widget.memberId;
    if (id == null) return null;
    for (final member in ref.read(membersControllerProvider).members) {
      if (member.id == id) return member;
    }
    return null;
  }

  static String _formatDecimal(double? value) {
    if (value == null) return '';
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  Future<void> _initForm() async {
    if (_initialized) return;

    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;

    if (draft != null) {
      _nameController.text = draft['name'] as String? ?? '';
      _relationController.text = draft['relation'] as String? ?? '';
      _birthDateController.text = draft['birthDate'] as String? ?? '';
      _heightController.text = draft['heightCm'] as String? ?? '';
      _weightController.text = draft['weightKg'] as String? ?? '';
      _emergencyNameController.text = draft['emergencyName'] as String? ?? '';
      _emergencyPhoneController.text =
          draft['emergencyPhone'] as String? ?? '';
      _gender = (draft['gender'] as num?)?.toInt() ?? 0;
      _bloodType = (draft['bloodType'] as num?)?.toInt() ?? 0;
      _isManaged = draft['isManaged'] == true;
    } else if (widget.memberId != null) {
      final member = _findMember();
      if (member == null) {
        setState(() {
          _notFound = true;
          _initialized = true;
        });
        return;
      }
      _original = member;
      _nameController.text = member.name;
      _relationController.text = member.relation ?? '';
      _birthDateController.text = member.birthDate ?? '';
      _heightController.text = _formatDecimal(member.heightCm);
      _weightController.text = _formatDecimal(member.weightKg);
      _emergencyNameController.text = member.emergencyContact?.name ?? '';
      _emergencyPhoneController.text = member.emergencyContact?.phone ?? '';
      _gender = member.gender;
      _bloodType = member.bloodType ?? 0;
      _isManaged = member.isManaged;
    }

    if (!mounted) return;
    setState(() => _initialized = true);
  }

  bool _isDraftEmpty() {
    return _nameController.text.trim().isEmpty &&
        _relationController.text.trim().isEmpty &&
        _birthDateController.text.trim().isEmpty &&
        _heightController.text.trim().isEmpty &&
        _weightController.text.trim().isEmpty &&
        _emergencyNameController.text.trim().isEmpty &&
        _emergencyPhoneController.text.trim().isEmpty &&
        _gender == 0 &&
        _bloodType == 0 &&
        !_isManaged;
  }

  Future<void> _saveDraft() async {
    final store = ref.read(localStoreProvider);
    if (_isDraftEmpty()) {
      await store.remove(_draftKey);
      return;
    }
    await store.setJson(_draftKey, {
      'name': _nameController.text.trim(),
      'relation': _relationController.text.trim(),
      'gender': _gender,
      'birthDate': _birthDateController.text.trim(),
      'heightCm': _heightController.text.trim(),
      'weightKg': _weightController.text.trim(),
      'bloodType': _bloodType,
      'isManaged': _isManaged,
      'emergencyName': _emergencyNameController.text.trim(),
      'emergencyPhone': _emergencyPhoneController.text.trim(),
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  static double? _parseNullableDouble(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  String? _validateBirthDate(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final date = parseDateOnlyText(text);
    if (date == null) return '请输入正确日期（YYYY-MM-DD）';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (date.isAfter(today)) return '出生日期不能晚于今天';
    return null;
  }

  String? _validateHeight(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    if (!_oneDecimalPattern.hasMatch(text)) return '请输入数字（最多 1 位小数）';
    final number = double.tryParse(text);
    if (number == null || number < 10 || number > 300) {
      return '请输入 10-300 之间的身高（cm）';
    }
    return null;
  }

  String? _validateWeight(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    if (!_oneDecimalPattern.hasMatch(text)) return '请输入数字（最多 1 位小数）';
    final number = double.tryParse(text);
    if (number == null || number < 0.5 || number > 500) {
      return '请输入 0.5-500 之间的体重（kg）';
    }
    return null;
  }

  String? _validateEmergencyName(String? value) {
    final name = value?.trim() ?? '';
    final phone = _emergencyPhoneController.text.trim();
    if (name.isEmpty && phone.isEmpty) return null;
    if (name.isEmpty) return '请填写紧急联系人姓名';
    return null;
  }

  String? _validateEmergencyPhone(String? value) {
    final phone = value?.trim() ?? '';
    final name = _emergencyNameController.text.trim();
    if (name.isEmpty && phone.isEmpty) return null;
    if (phone.isEmpty) return '请填写紧急联系人手机号';
    if (!_phonePattern.hasMatch(phone)) return '请输入正确的 11 位手机号';
    return null;
  }

  Future<bool> _confirmGuardian() async {
    var agreed = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('监护人确认'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '该成员未满 14 周岁，其个人信息属于敏感个人信息。请确认您是孩子的监护人，并已阅读并同意《儿童个人信息处理规则》。',
                ),
                CheckboxListTile(
                  key: const Key('guardian_confirm_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: agreed,
                  onChanged: (value) =>
                      setDialogState(() => agreed = value ?? false),
                  title: const Text('我是其监护人，已阅读并同意《儿童个人信息处理规则》'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const Key('guardian_confirm_button'),
              onPressed:
                  agreed ? () => Navigator.of(dialogContext).pop(true) : null,
              child: const Text('确认并保存'),
            ),
          ],
        ),
      ),
    );
    return result == true;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    final name = _nameController.text.trim();
    final relation = _relationController.text.trim();
    final birthDateText = _birthDateController.text.trim();
    final birthDate = birthDateText.isEmpty ? null : birthDateText;
    final heightCm = _parseNullableDouble(_heightController.text);
    final weightKg = _parseNullableDouble(_weightController.text);
    final emergencyName = _emergencyNameController.text.trim();
    final emergencyPhone = _emergencyPhoneController.text.trim();
    final emergencyContact = (emergencyName.isEmpty && emergencyPhone.isEmpty)
        ? null
        : EmergencyContact(name: emergencyName, phone: emergencyPhone);

    final isChild = Member.isUnder14(birthDate);
    final needsGuardianConfirm = isChild &&
        (widget.memberId == null || _original?.birthDate != birthDate);
    var guardianConfirmed = false;
    if (needsGuardianConfirm) {
      final confirmed = await _confirmGuardian();
      if (!confirmed) return;
      guardianConfirmed = true;
    }
    if (!mounted) return;

    setState(() => _submitting = true);
    final controller = ref.read(membersControllerProvider.notifier);
    try {
      if (widget.memberId == null) {
        await controller.create(
          name: name,
          relation: relation,
          gender: _gender,
          birthDate: birthDate,
          heightCm: heightCm,
          weightKg: weightKg,
          bloodType: _bloodType,
          isManaged: _isManaged,
          emergencyContact: emergencyContact,
          guardianConfirmed: guardianConfirmed,
        );
      } else {
        await controller.update(
          widget.memberId!,
          name: name,
          relation: relation,
          gender: _gender,
          birthDate: birthDate,
          heightCm: heightCm,
          weightKg: weightKg,
          bloodType: _bloodType,
          isManaged: _isManaged,
          emergencyContact: emergencyContact,
          guardianConfirmed: guardianConfirmed,
        );
      }
      await ref.read(localStoreProvider).remove(_draftKey);
      // 首次建档会自动设为当前成员并更新登录态缓存，等一帧让路由刷新完成后再返回
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/');
      }
    } on ApiException catch (error) {
      _showMessage(error.message);
    } catch (_) {
      _showMessage('保存失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _onFieldChanged({bool refresh = false}) {
    if (refresh) {
      setState(() {});
    }
    unawaited(_saveDraft());
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.memberId != null;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final isChildHint = Member.isUnder14(_birthDateController.text.trim());

    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? '编辑成员' : '新建成员')),
      body: _notFound
          ? const Center(child: Text('成员不存在或已被删除'))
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
                          Text('基本信息', style: textTheme.titleMedium),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const Key('member_name_field'),
                            controller: _nameController,
                            maxLength: 32,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: '称呼',
                              hintText: '例如：王奶奶、小明',
                              counterText: '',
                            ),
                            validator: (value) =>
                                (value?.trim().isNotEmpty ?? false)
                                    ? null
                                    : '请输入成员称呼',
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('member_relation_field'),
                            controller: _relationController,
                            maxLength: 16,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: '称谓（选填）',
                              hintText: '例如：奶奶、女儿',
                              counterText: '',
                            ),
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                            key: const Key('member_gender_field'),
                            initialValue: _gender,
                            decoration: const InputDecoration(labelText: '性别'),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('未知')),
                              DropdownMenuItem(value: 1, child: Text('男')),
                              DropdownMenuItem(value: 2, child: Text('女')),
                            ],
                            onChanged: (value) {
                              setState(() => _gender = value ?? 0);
                              unawaited(_saveDraft());
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('member_birth_date_field'),
                            controller: _birthDateController,
                            maxLength: 10,
                            keyboardType: TextInputType.datetime,
                            decoration: InputDecoration(
                              labelText: '出生日期（选填）',
                              hintText: '例如：1955-03-08',
                              counterText: '',
                              helperText: isChildHint
                                  ? '未满 14 周岁，保存时需确认监护人同意'
                                  : '格式：YYYY-MM-DD，用于年龄判断',
                            ),
                            validator: _validateBirthDate,
                            onChanged: (_) => _onFieldChanged(refresh: true),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextFormField(
                                  key: const Key('member_height_field'),
                                  controller: _heightController,
                                  maxLength: 5,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.]'),
                                    ),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: '身高（cm，选填）',
                                    hintText: '例如：160.5',
                                    counterText: '',
                                  ),
                                  validator: _validateHeight,
                                  onChanged: (_) => _onFieldChanged(),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  key: const Key('member_weight_field'),
                                  controller: _weightController,
                                  maxLength: 5,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.]'),
                                    ),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: '体重（kg，选填）',
                                    hintText: '例如：55.5',
                                    counterText: '',
                                  ),
                                  validator: _validateWeight,
                                  onChanged: (_) => _onFieldChanged(),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int>(
                            key: const Key('member_blood_type_field'),
                            initialValue: _bloodType,
                            decoration: const InputDecoration(labelText: '血型'),
                            items: const [
                              DropdownMenuItem(value: 0, child: Text('未知')),
                              DropdownMenuItem(value: 1, child: Text('A 型')),
                              DropdownMenuItem(value: 2, child: Text('B 型')),
                              DropdownMenuItem(value: 3, child: Text('AB 型')),
                              DropdownMenuItem(value: 4, child: Text('O 型')),
                              DropdownMenuItem(value: 5, child: Text('其他')),
                            ],
                            onChanged: (value) {
                              setState(() => _bloodType = value ?? 0);
                              unawaited(_saveDraft());
                            },
                          ),
                          const SizedBox(height: 4),
                          SwitchListTile(
                            key: const Key('member_managed_switch'),
                            contentPadding: EdgeInsets.zero,
                            title: const Text('由家人代管'),
                            subtitle: const Text('老人、小孩档案建议开启'),
                            value: _isManaged,
                            onChanged: (value) {
                              setState(() => _isManaged = value);
                              unawaited(_saveDraft());
                            },
                          ),
                          const SizedBox(height: 8),
                          Text('紧急联系人（选填）', style: textTheme.titleMedium),
                          const SizedBox(height: 4),
                          Text(
                            '紧急联系人信息将加密保存，仅家庭成员可见。',
                            style: textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const Key('member_emergency_name_field'),
                            controller: _emergencyNameController,
                            maxLength: 32,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: '紧急联系人姓名',
                              hintText: '例如：张三',
                              counterText: '',
                            ),
                            validator: _validateEmergencyName,
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            key: const Key('member_emergency_phone_field'),
                            controller: _emergencyPhoneController,
                            maxLength: 11,
                            keyboardType: TextInputType.phone,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: const InputDecoration(
                              labelText: '紧急联系人手机号',
                              hintText: '11 位手机号',
                              counterText: '',
                            ),
                            validator: _validateEmergencyPhone,
                            onChanged: (_) => _onFieldChanged(),
                          ),
                          const SizedBox(height: 24),
                          FilledButton(
                            key: const Key('member_save_button'),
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
