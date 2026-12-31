import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../application/health_items_controller.dart';
import '../application/members_controller.dart';
import '../domain/health_item.dart';
import '../domain/member.dart';

/// 成员档案页：基本信息 + 健康档案项（过敏 / 慢病 / 用药 / 手术 / 疫苗 / 家族史）。
class MemberProfilePage extends ConsumerWidget {
  const MemberProfilePage({super.key, required this.memberId});

  final String memberId;

  Member? _findMember(WidgetRef ref) {
    for (final member in ref.watch(membersControllerProvider).members) {
      if (member.id == memberId) return member;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membersState = ref.watch(membersControllerProvider);
    final member = _findMember(ref);
    if (member == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('健康档案')),
        body: Center(
          child: membersState.loading
              ? const CircularProgressIndicator()
              : const Text('成员不存在或已被删除'),
        ),
      );
    }

    return DefaultTabController(
      length: 1 + HealthItemTypes.all.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${member.name} 的健康档案'),
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              const Tab(text: '基本信息'),
              for (final type in HealthItemTypes.all)
                Tab(text: HealthItemTypes.label(type)),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _BasicInfoTab(member: member),
            for (final type in HealthItemTypes.all)
              _HealthItemsTab(memberId: member.id, type: type),
          ],
        ),
      ),
    );
  }
}

class _BasicInfoTab extends StatelessWidget {
  const _BasicInfoTab({required this.member});

  final Member member;

  static String _genderLabel(int gender) {
    switch (gender) {
      case 1:
        return '男';
      case 2:
        return '女';
      default:
        return '未知';
    }
  }

  static String _bloodTypeLabel(int? bloodType) {
    switch (bloodType) {
      case 1:
        return 'A 型';
      case 2:
        return 'B 型';
      case 3:
        return 'AB 型';
      case 4:
        return 'O 型';
      case 5:
        return '其他';
      default:
        return '未知';
    }
  }

  static String _formatNumber(double? value) {
    if (value == null) return '未填写';
    final text = value.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final birthDate = member.birthDate;
    final contact = member.emergencyContact;
    final birthText = birthDate == null
        ? '未填写'
        : (member.isChild ? '$birthDate（未满 14 周岁）' : birthDate);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InfoRow(label: '称呼', value: member.name),
                _InfoRow(label: '称谓', value: member.relation ?? '未填写'),
                _InfoRow(label: '性别', value: _genderLabel(member.gender)),
                _InfoRow(label: '出生日期', value: birthText),
                _InfoRow(
                  label: '身高',
                  value: member.heightCm == null
                      ? '未填写'
                      : '${_formatNumber(member.heightCm)} cm',
                ),
                _InfoRow(
                  label: '体重',
                  value: member.weightKg == null
                      ? '未填写'
                      : '${_formatNumber(member.weightKg)} kg',
                ),
                _InfoRow(
                  label: '血型',
                  value: _bloodTypeLabel(member.bloodType),
                ),
                _InfoRow(
                  label: '家人代管',
                  value: member.isManaged ? '是' : '否',
                ),
                _InfoRow(
                  label: '紧急联系人',
                  value: contact == null
                      ? '未填写'
                      : '${contact.name}  ${contact.phone}',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          key: const Key('member_edit_basic_button'),
          onPressed: () => context.push('/members/${member.id}/edit'),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('编辑基本信息'),
        ),
        const SizedBox(height: 12),
        Text(
          '切换上方标签页可管理过敏、慢病、用药、手术、疫苗与家族史。',
          style: textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, style: theme.textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}

class _HealthItemsTab extends ConsumerWidget {
  const _HealthItemsTab({required this.memberId, required this.type});

  final String memberId;
  final int type;

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    HealthItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除健康档案项'),
        content: Text('确定删除【${item.name}】吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('health_item_delete_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      await ref
          .read(healthItemsControllerProvider(memberId).notifier)
          .delete(item.id);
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
    final theme = Theme.of(context);
    final label = HealthItemTypes.label(type);
    final state = ref.watch(healthItemsControllerProvider(memberId));
    final items = state.items.where((item) => item.type == type).toList();
    final addButton = FilledButton.icon(
      key: Key('health_item_add_$type'),
      onPressed: () => context.push(
        '/members/$memberId/health-items/new?type=$type',
      ),
      icon: const Icon(Icons.add),
      label: Text('添加$label'),
    );

    if (state.loading && state.items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(state.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                key: Key('health_items_retry_$type'),
                onPressed: () => ref
                    .read(healthItemsControllerProvider(memberId).notifier)
                    .load(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref
          .read(healthItemsControllerProvider(memberId).notifier)
          .load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Column(
                children: [
                  Icon(
                    Icons.folder_open_outlined,
                    size: 48,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text('暂无$label记录', style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 16),
                  addButton,
                ],
              ),
            )
          else ...[
            Align(alignment: Alignment.centerRight, child: addButton),
            const SizedBox(height: 8),
            for (final item in items)
              Card(
                key: Key('health_item_card_${item.id}'),
                child: ListTile(
                  title: Text(item.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.detailSummary != null)
                        Text(item.detailSummary!),
                      if (item.notedAt != null || !item.isActive)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            [
                              if (item.notedAt != null) item.notedAt!,
                              if (!item.isActive) '已结束/停用',
                            ].join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        key: Key('health_item_edit_${item.id}'),
                        tooltip: '编辑',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => context.push(
                          '/members/$memberId/health-items/${item.id}/edit',
                        ),
                      ),
                      IconButton(
                        key: Key('health_item_delete_${item.id}'),
                        tooltip: '删除',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(context, ref, item),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
