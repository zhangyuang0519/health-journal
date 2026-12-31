import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/settings/elder_mode_provider.dart';
import '../../auth/application/auth_controller.dart';

/// 首页占位（步骤 8 只做骨架：账号信息、当前成员占位、老人模式开关、退出登录）。
/// 底部 3 Tab 主框架与成员切换器在后续步骤接入。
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
      appBar: AppBar(title: const Text('健康纪')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '您好，${user?.displayName ?? '家人'}',
            style: textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            '健康助手与健康记录功能将在后续步骤接入',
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
                    ? '尚未选择（成员管理将在步骤 9 接入）'
                    : currentMember.label,
              ),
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
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('AI 健康助手'),
              subtitle: const Text('健康问答 · 体检报告解读（步骤 11 接入）'),
              enabled: false,
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.edit_note_outlined),
              title: const Text('健康记录'),
              subtitle: const Text('体检报告 · 就诊 · 日常测量（步骤 15 接入）'),
              enabled: false,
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
