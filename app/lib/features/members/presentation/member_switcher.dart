import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../application/members_controller.dart';
import '../domain/member.dart';

/// 顶部成员切换器：常驻显示当前成员称呼，点击弹出成员列表。
class MemberSwitcherButton extends ConsumerWidget {
  const MemberSwitcherButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    final membersState = ref.watch(membersControllerProvider);
    final label = current?.label ??
        (membersState.members.isEmpty ? '添加成员' : '选择成员');

    return TextButton.icon(
      key: const Key('member_switcher_button'),
      onPressed: () => showMemberSwitcherSheet(context, ref),
      icon: const Icon(Icons.person_outline),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }
}

/// 弹出成员切换底部面板（成员列表 + 管理成员入口）。
Future<void> showMemberSwitcherSheet(
  BuildContext pageContext,
  WidgetRef ref,
) async {
  await showModalBottomSheet<void>(
    context: pageContext,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (sheetRefContext, sheetRef, _) {
        final state = sheetRef.watch(membersControllerProvider);
        final current = sheetRef.watch(currentMemberProvider);
        final theme = Theme.of(sheetRefContext);
        void close() => Navigator.of(sheetContext).pop();

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text('切换成员', style: theme.textTheme.titleMedium),
                ),
                if (state.loading && state.members.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.error != null && state.members.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(state.error!),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: () => sheetRef
                              .read(membersControllerProvider.notifier)
                              .load(),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  )
                else if (state.members.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '还没有健康成员，先添加一位家人吧',
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final member in state.members)
                          ListTile(
                            key: Key('member_switcher_item_${member.id}'),
                            leading: const Icon(Icons.person_outline),
                            title: Text(member.label),
                            trailing: current?.id == member.id
                                ? Icon(
                                    Icons.check_circle_outline,
                                    color: theme.colorScheme.primary,
                                  )
                                : null,
                            onTap: () {
                              final isCurrent = current?.id == member.id;
                              close();
                              if (!isCurrent && pageContext.mounted) {
                                unawaited(
                                  confirmAndSwitchMember(
                                    pageContext,
                                    ref,
                                    member,
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('member_switcher_add_button'),
                  leading: const Icon(Icons.person_add_alt_1),
                  title: const Text('新建成员'),
                  onTap: () {
                    close();
                    if (pageContext.mounted) {
                      pageContext.push('/members/new');
                    }
                  },
                ),
                ListTile(
                  key: const Key('member_switcher_manage_button'),
                  leading: const Icon(Icons.group_outlined),
                  title: const Text('管理成员'),
                  onTap: () {
                    close();
                    if (pageContext.mounted) {
                      pageContext.push('/members');
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// 切换前二次确认（设计文档 2.2：避免把小孩的症状问成老人的）。
Future<void> confirmAndSwitchMember(
  BuildContext context,
  WidgetRef ref,
  Member target,
) async {
  final current = ref.read(currentMemberProvider);
  if (current?.id == target.id) {
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('切换当前成员'),
      content: Text(
        current == null
            ? '确定切换到【${target.name}】吗？'
            : '当前正在为【${current.name}】咨询，确定切换到【${target.name}】吗？',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('member_switch_confirm_button'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('切换'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) {
    return;
  }

  try {
    await ref.read(membersControllerProvider.notifier).switchTo(target);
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
        ..showSnackBar(const SnackBar(content: Text('切换失败，请稍后重试')));
    }
  }
}
