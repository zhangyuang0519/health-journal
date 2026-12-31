import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member.dart';
import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../application/members_controller.dart';
import '../domain/member.dart';
import 'member_switcher.dart';

/// 成员管理：列表、切换、新建、编辑、删除（步骤 9 最简页面）。
class MembersPage extends ConsumerWidget {
  const MembersPage({super.key});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Member member,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除成员'),
        content: Text('确定删除成员【${member.name}】吗？删除后其健康记录将不可见。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('member_delete_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      await ref.read(membersControllerProvider.notifier).delete(member.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('已删除【${member.name}】')));
      }
    } on ApiException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('删除失败，请稍后重试')));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(membersControllerProvider);
    final current = ref.watch(currentMemberProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('成员管理')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('member_add_button'),
        onPressed: () => context.push('/members/new'),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('新建成员'),
      ),
      body: _buildBody(context, ref, state, current, theme),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    MembersState state,
    CurrentMember? current,
    ThemeData theme,
  ) {
    if (state.loading && state.members.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.error != null && state.members.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(state.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('members_retry_button'),
                onPressed: () =>
                    ref.read(membersControllerProvider.notifier).load(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.members.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.group_outlined,
                size: 56,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                '还没有健康成员，先添加一位家人吧',
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const Key('members_empty_add_button'),
                onPressed: () => context.push('/members/new'),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('新建成员'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(membersControllerProvider.notifier).load(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        itemCount: state.members.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final member = state.members[index];
          final isCurrent = current?.id == member.id;
          return Card(
            key: Key('member_card_${member.id}'),
            child: ListTile(
              leading: CircleAvatar(
                child: Icon(
                  isCurrent ? Icons.check : Icons.person_outline,
                ),
              ),
              title: Text(member.label),
              subtitle: Text(isCurrent ? '当前成员' : '点击切换为当前成员'),
              onTap: () => confirmAndSwitchMember(context, ref, member),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('member_profile_${member.id}'),
                    tooltip: '健康档案',
                    icon: const Icon(Icons.folder_shared_outlined),
                    onPressed: () =>
                        context.push('/members/${member.id}/profile'),
                  ),
                  IconButton(
                    key: Key('member_edit_${member.id}'),
                    tooltip: '编辑',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => context.push('/members/${member.id}/edit'),
                  ),
                  IconButton(
                    key: Key('member_delete_${member.id}'),
                    tooltip: '删除',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(context, ref, member),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
