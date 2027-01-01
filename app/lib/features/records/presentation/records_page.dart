import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../members/presentation/member_switcher.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';

/// 健康记录列表页（当前成员：体检报告 / 就诊记录 / 复诊提醒 / 日常测量 / 用药记录）。
class RecordsPage extends ConsumerStatefulWidget {
  const RecordsPage({super.key});

  @override
  ConsumerState<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends ConsumerState<RecordsPage> {
  int? _filterType;

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(currentMemberProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('健康记录'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 4),
            child: MemberSwitcherButton(),
          ),
        ],
      ),
      body: current == null ? const _NoMemberView() : _buildList(current.id),
    );
  }

  Widget _buildList(String memberId) {
    final state = ref.watch(recordsControllerProvider(memberId));
    final controller = ref.read(recordsControllerProvider(memberId).notifier);

    if (state.loading && state.records.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(state.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('records_retry_button'),
                onPressed: controller.load,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    final filtered = _filterType == null
        ? state.records
        : state.records.where((r) => r.type == _filterType).toList();

    return RefreshIndicator(
      onRefresh: controller.load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _FilterBar(
            selected: _filterType,
            onSelected: (type) => setState(() => _filterType = type),
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            _EmptyView(filterType: _filterType)
          else
            for (final record in filtered) _RecordCard(record: record),
        ],
      ),
    );
  }
}

class _NoMemberView extends StatelessWidget {
  const _NoMemberView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.person_search_outlined, size: 48),
            const SizedBox(height: 12),
            const Text('请先选择或添加健康成员'),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('records_choose_member_button'),
              onPressed: () => context.push('/members'),
              child: const Text('去管理成员'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onSelected});

  final int? selected;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              key: const Key('records_filter_all'),
              label: const Text('全部'),
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            ),
          ),
          for (final type in RecordTypes.all)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('records_filter_$type'),
                label: Text(RecordTypes.label(type)),
                selected: selected == type,
                onSelected: (_) => onSelected(type),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView({required this.filterType});

  final int? filterType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = filterType == null
        ? '还没有健康记录'
        : '暂无${RecordTypes.label(filterType!)}记录';
    return Padding(
      padding: const EdgeInsets.only(top: 64),
      child: Column(
        children: [
          Icon(
            Icons.folder_open_outlined,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(text, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.record});

  final HealthRecord record;

  static IconData iconFor(int type) {
    switch (type) {
      case RecordTypes.checkup:
        return Icons.description_outlined;
      case RecordTypes.visit:
        return Icons.local_hospital_outlined;
      case RecordTypes.revisit:
        return Icons.event_repeat_outlined;
      case RecordTypes.dailyMeasure:
        return Icons.monitor_heart_outlined;
      case RecordTypes.medication:
        return Icons.medication_outlined;
      default:
        return Icons.article_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = record.summary;
    return Card(
      key: Key('record_card_${record.id}'),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.secondaryContainer,
          foregroundColor: theme.colorScheme.onSecondaryContainer,
          child: Icon(iconFor(record.type)),
        ),
        title: Text(record.displayTitle),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              '${record.typeLabel} · ${formatRecordOccurredAt(record.occurredAt)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (summary != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(summary),
              ),
          ],
        ),
      ),
    );
  }
}
