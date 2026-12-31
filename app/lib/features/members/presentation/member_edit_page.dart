import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../application/members_controller.dart';
import '../domain/member.dart';

/// 新建 / 编辑成员（步骤 9 最简表单：称呼 + 称谓；草稿自动保存）。
class MemberEditPage extends ConsumerStatefulWidget {
  const MemberEditPage({super.key, this.memberId});

  final String? memberId;

  @override
  ConsumerState<MemberEditPage> createState() => _MemberEditPageState();
}

class _MemberEditPageState extends ConsumerState<MemberEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _relationController = TextEditingController();

  late final String _draftKey;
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

  Future<void> _initForm() async {
    if (_initialized) return;
    _initialized = true;

    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted) return;

    if (draft != null) {
      _nameController.text = draft['name'] as String? ?? '';
      _relationController.text = draft['relation'] as String? ?? '';
      return;
    }

    if (widget.memberId != null) {
      final member = _findMember();
      if (member == null) {
        setState(() => _notFound = true);
        return;
      }
      _nameController.text = member.name;
      _relationController.text = member.relation ?? '';
    }
  }

  Future<void> _saveDraft() async {
    final store = ref.read(localStoreProvider);
    final name = _nameController.text.trim();
    final relation = _relationController.text.trim();
    if (name.isEmpty && relation.isEmpty) {
      await store.remove(_draftKey);
      return;
    }
    await store.setJson(_draftKey, {
      'name': name,
      'relation': relation,
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _submitting = true);

    final name = _nameController.text.trim();
    final relation = _relationController.text.trim();
    final controller = ref.read(membersControllerProvider.notifier);
    try {
      if (widget.memberId == null) {
        await controller.create(name: name, relation: relation);
      } else {
        await controller.update(widget.memberId!, name: name, relation: relation);
      }
      await ref.read(localStoreProvider).remove(_draftKey);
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

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.memberId != null;
    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? '编辑成员' : '新建成员')),
      body: _notFound
          ? const Center(child: Text('成员不存在或已被删除'))
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
                        onChanged: (_) => unawaited(_saveDraft()),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        key: const Key('member_relation_field'),
                        controller: _relationController,
                        maxLength: 16,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(
                          labelText: '称谓（选填）',
                          hintText: '例如：奶奶、女儿',
                          counterText: '',
                        ),
                        onChanged: (_) => unawaited(_saveDraft()),
                        onFieldSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        key: const Key('member_save_button'),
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
            ),
    );
  }
}
