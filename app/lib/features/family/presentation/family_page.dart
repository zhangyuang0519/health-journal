import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../members/application/members_controller.dart';
import '../application/family_controller.dart';
import '../domain/family_models.dart';

/// 家庭管理页（步骤 20）：
/// 家庭信息与角色、邀请码生成/复制/重置、凭码加入家庭、
/// 账号列表与所有者操作（移除、转让、解散冷静期）。
class FamilyPage extends ConsumerStatefulWidget {
  const FamilyPage({super.key});

  @override
  ConsumerState<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends ConsumerState<FamilyPage> {
  final _joinController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _joinController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
    required Key confirmKey,
    bool destructive = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: confirmKey,
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                    foregroundColor:
                        Theme.of(dialogContext).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<String?> _runAction(
    Future<String?> Function() action, {
    String? successMessage,
    bool reloadMembers = false,
  }) async {
    if (_busy) return '正在处理，请稍候';
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return error;
    setState(() => _busy = false);
    if (error != null) {
      _showMessage(error);
      return error;
    }
    if (reloadMembers) {
      await ref.read(membersControllerProvider.notifier).load();
      if (!mounted) return null;
    }
    if (successMessage != null) _showMessage(successMessage);
    return null;
  }

  Future<void> _generateInviteCode({required bool isReset}) async {
    if (_busy) return;
    if (isReset) {
      final confirmed = await _confirm(
        title: '重置邀请码',
        content: '重置后旧邀请码立即失效，需把新邀请码发给家人。',
        confirmLabel: '重置',
        confirmKey: const Key('family_invite_reset_confirm_button'),
      );
      if (!confirmed || !mounted) return;
    }
    await _runAction(
      () => ref.read(familyControllerProvider.notifier).generateInviteCode(),
      successMessage: '邀请码已生成，7 天内有效',
    );
  }

  Future<void> _copyInviteCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    _showMessage('邀请码已复制');
  }

  Future<void> _joinFamily() async {
    if (_busy) return;
    final code = _joinController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _showMessage('请输入 6 位数字邀请码');
      return;
    }
    final confirmed = await _confirm(
      title: '加入家庭',
      content: '加入后可以查看该家庭的全部健康数据（成员档案、记录与 AI 对话）。\n'
          '若当前家庭已建有健康成员或其他账号，需先处理后再加入。',
      confirmLabel: '确认加入',
      confirmKey: const Key('family_join_confirm_button'),
    );
    if (!confirmed || !mounted) return;
    final error = await _runAction(
      () => ref.read(familyControllerProvider.notifier).joinFamily(code),
      successMessage: '已加入家庭',
      reloadMembers: true,
    );
    if (error == null && mounted) {
      _joinController.clear();
      setState(() {});
    }
  }

  Future<void> _removeUser(FamilyUser user) async {
    if (_busy) return;
    final confirmed = await _confirm(
      title: '移除账号',
      content: '确定将「${user.displayName}」移出家庭吗？'
          '移除后对方立即失去本家庭全部数据的访问权，其录入的记录与对话保留在家庭内。',
      confirmLabel: '移除',
      confirmKey: const Key('family_remove_confirm_button'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _runAction(
      () => ref
          .read(familyControllerProvider.notifier)
          .removeUser(user.userId),
      successMessage: '已移除该账号',
    );
  }

  Future<void> _transferOwner(FamilyUser user) async {
    if (_busy) return;
    final confirmed = await _confirm(
      title: '转让所有者',
      content: '确定把所有者转让给「${user.displayName}」吗？'
          '转让后你将变为管理者，不能再移除账号或解散家庭。',
      confirmLabel: '确认转让',
      confirmKey: const Key('family_transfer_confirm_button'),
    );
    if (!confirmed || !mounted) return;
    await _runAction(
      () => ref
          .read(familyControllerProvider.notifier)
          .transferOwner(user.userId),
      successMessage: '已转让所有者',
    );
  }

  Future<void> _requestDissolve(FamilyInfo family) async {
    if (_busy) return;
    final confirmed = await _confirm(
      title: '解散家庭',
      content: '解散申请提交后有 7 天冷静期，冷静期内可随时取消。\n'
          '到期后家庭及全部健康数据（成员档案、健康记录、AI 对话）将被删除且不可恢复。',
      confirmLabel: '仍要解散',
      confirmKey: const Key('family_dissolve_confirm_button'),
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _runAction(
      () => ref.read(familyControllerProvider.notifier).requestDissolve(),
      successMessage: '已发起解散，7 天内可取消',
    );
    if (mounted) {
      await ref.read(membersControllerProvider.notifier).load();
    }
  }

  Future<void> _cancelDissolve() async {
    await _runAction(
      () => ref.read(familyControllerProvider.notifier).cancelDissolve(),
      successMessage: '已取消解散',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(familyControllerProvider);
    final family = state.family;

    return Scaffold(
      appBar: AppBar(title: const Text('家庭管理')),
      body: state.loading && !state.loaded
          ? const Center(child: CircularProgressIndicator())
          : state.error != null && family == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(state.error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          key: const Key('family_retry_button'),
                          onPressed: () => unawaited(
                            ref
                                .read(familyControllerProvider.notifier)
                                .load(),
                          ),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () =>
                      ref.read(familyControllerProvider.notifier).load(),
                  child: ListView(
                    key: const Key('family_page'),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (family == null)
                        const Text('暂未获取到家庭信息')
                      else ...[
                        _buildFamilyInfoCard(theme, family, state.users.length),
                        if (family.hasPendingDissolve)
                          _buildDissolveNotice(theme, family),
                        const SizedBox(height: 12),
                        _buildInviteCard(theme, family),
                        const SizedBox(height: 12),
                        _buildJoinCard(theme),
                        const SizedBox(height: 12),
                        _buildUsersCard(theme, family, state.users),
                        if (family.isOwner && !family.hasPendingDissolve) ...[
                          const SizedBox(height: 20),
                          OutlinedButton(
                            key: const Key('family_dissolve_button'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: theme.colorScheme.error,
                              side: BorderSide(color: theme.colorScheme.error),
                            ),
                            onPressed: _busy
                                ? null
                                : () => unawaited(_requestDissolve(family)),
                            child: const Text('解散家庭'),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '仅所有者可解散；提交后有 7 天冷静期，到期后全部数据删除。',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _buildFamilyInfoCard(
    ThemeData theme,
    FamilyInfo family,
    int usersLength,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    family.name,
                    key: const Key('family_name'),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                Chip(
                  key: const Key('family_role_chip'),
                  label: Text(family.myRoleLabel),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '家庭账号 ${family.userCount}/${family.maxUsers} · '
              '健康成员 ${family.memberCount}/${family.maxMembers}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (usersLength > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  family.isOwner
                      ? '你是家庭所有者，可邀请家人、移除账号、转让所有者与解散家庭。'
                      : '你是家庭管理者，可邀请家人、共同管理健康成员与记录。',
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

  Widget _buildDissolveNotice(ThemeData theme, FamilyInfo family) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        key: const Key('family_dissolve_notice'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '已申请解散家庭，将于 ${_formatDateTime(family.dissolveScheduledAt)} 自动解散并删除全部健康数据。'
                    '${family.isOwner ? '冷静期内可取消。' : '如需继续使用，请联系家庭所有者取消。'}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
            if (family.isOwner)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('family_dissolve_cancel_button'),
                  onPressed: _busy ? null : () => unawaited(_cancelDissolve()),
                  child: const Text('取消解散'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteCard(ThemeData theme, FamilyInfo family) {
    final code = family.inviteCode;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('邀请家人加入', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '邀请码 7 天有效。加入后可查看本家庭全部健康数据，请只邀请监护人或经监护人授权的照护者。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (code != null) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      code,
                      key: const Key('family_invite_code'),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        letterSpacing: 6,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('family_invite_copy_button'),
                    tooltip: '复制邀请码',
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () => unawaited(_copyInviteCode(code)),
                  ),
                ],
              ),
              if (family.inviteCodeExpiresAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '有效期至 ${_formatDateTime(family.inviteCodeExpiresAt)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ] else
              Text(
                '尚未生成邀请码',
                key: const Key('family_invite_empty'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 10),
            if (family.hasPendingDissolve)
              Text(
                '已申请解散，暂时不能生成邀请码',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              )
            else
              FilledButton.tonalIcon(
                key: Key(
                  code == null
                      ? 'family_invite_generate_button'
                      : 'family_invite_reset_button',
                ),
                onPressed: _busy
                    ? null
                    : () => unawaited(
                          _generateInviteCode(isReset: code != null),
                        ),
                icon: Icon(code == null ? Icons.add : Icons.refresh),
                label: Text(code == null ? '生成邀请码' : '重置邀请码'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildJoinCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('加入其他家庭', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '输入家人给的 6 位邀请码即可加入，加入后角色为管理者，可查看对方家庭全部健康数据。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('family_join_code_field'),
                    controller: _joinController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: '邀请码',
                      hintText: '6 位数字',
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('family_join_button'),
                  onPressed: _busy ||
                          !RegExp(r'^\d{6}$')
                              .hasMatch(_joinController.text.trim())
                      ? null
                      : () => unawaited(_joinFamily()),
                  child: const Text('加入家庭'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUsersCard(
    ThemeData theme,
    FamilyInfo family,
    List<FamilyUser> users,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '家庭账号（${users.length}/${family.maxUsers}）',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            if (users.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '暂无账号信息',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final user in users)
              Padding(
                key: Key('family_user_${user.userId}'),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          child: Icon(
                            user.isOwner
                                ? Icons.star_outline
                                : Icons.person_outline,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.isSelf
                                    ? '${user.displayName}（我）'
                                    : user.displayName,
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                [
                                  user.roleLabel,
                                  if (user.phoneMasked != null)
                                    user.phoneMasked!,
                                  if (user.joinedAt != null)
                                    '加入于 ${_formatDate(user.joinedAt)}',
                                ].join(' · '),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (family.isOwner && !user.isSelf && !user.isOwner)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 42),
                        child: Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              key: Key('family_transfer_${user.userId}'),
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(_transferOwner(user)),
                              child: const Text('转让所有者'),
                            ),
                            OutlinedButton(
                              key: Key('family_remove_${user.userId}'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: theme.colorScheme.error,
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(_removeUser(user)),
                              child: const Text('移除'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _formatDateTime(String? raw) {
  if (raw == null || raw.isEmpty) return '-';
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return raw;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${parsed.year}-${two(parsed.month)}-${two(parsed.day)} '
      '${two(parsed.hour)}:${two(parsed.minute)}';
}

String _formatDate(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return raw;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${parsed.year}-${two(parsed.month)}-${two(parsed.day)}';
}
