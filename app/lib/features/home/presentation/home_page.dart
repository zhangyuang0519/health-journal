import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/settings/elder_mode_provider.dart';
import '../../auth/application/auth_controller.dart';
import '../../members/presentation/member_switcher.dart';

/// 首页（步骤 9：顶部成员切换器 + 当前成员入口；底部 3 Tab 在后续步骤接入）。
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final currentMember = ref.watch(currentMemberProvider);
    final elderMode = ref.watch(elderModeProvider);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final user = auth.user;

    return Scaffold(
      appBar: AppBar(
        title: const MemberSwitcherButton(),
        actions: [
          IconButton(
            key: const Key('home_members_button'),
            tooltip: '成员管理',
            icon: const Icon(Icons.group_outlined),
            onPressed: () => context.push('/members'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '您好，${user?.displayName ?? '家人'}',
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            '健康助手随时可问，健康记录随时可记',
            style: textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              key: const Key('home_current_member_tile'),
              leading: const Icon(Icons.person_outline),
              title: const Text('当前成员'),
              subtitle: Text(
                currentMember == null
                    ? '尚未选择成员，点击添加或切换'
                    : currentMember.label,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/members'),
            ),
          ),
          Card(
            child: ListTile(
              key: const Key('home_family_entry'),
              leading: const Icon(Icons.family_restroom_outlined),
              title: const Text('家庭管理'),
              subtitle: const Text('邀请家人 · 加入家庭 · 账号与角色'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/family'),
            ),
          ),
          Card(
            child: SwitchListTile(
              key: const Key('home_elder_mode_switch'),
              secondary: const Icon(Icons.accessibility_new),
              title: const Text('老人模式'),
              subtitle: const Text('全局字体放大 ×1.4'),
              value: elderMode,
              onChanged: (value) =>
                  ref.read(elderModeProvider.notifier).setEnabled(value),
            ),
          ),
          Card(
            child: ListTile(
              key: const Key('home_chat_entry'),
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('AI 健康助手'),
              subtitle: const Text('健康问答 · 体检报告解读（AI 生成，仅供参考）'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/chat'),
            ),
          ),
          Card(
            child: ListTile(
              key: const Key('home_records_entry'),
              leading: const Icon(Icons.edit_note_outlined),
              title: const Text('健康记录'),
              subtitle: const Text('体检报告 · 就诊 · 日常测量 · 用药'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/records'),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            key: const Key('home_logout_button'),
            onPressed: () =>
                ref.read(authControllerProvider.notifier).logout(),
            child: const Text('退出登录'),
          ),
        ],
      ),
    );
  }
}
