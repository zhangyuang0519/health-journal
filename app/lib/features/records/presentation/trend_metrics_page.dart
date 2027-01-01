import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../../members/presentation/member_switcher.dart';
import '../data/trend_repository.dart';
import '../domain/record.dart';
import '../domain/trend.dart';

/// 指标趋势入口页：当前成员有数值数据的可画趋势指标列表。
class TrendMetricsPage extends ConsumerWidget {
  const TrendMetricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('指标趋势'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 4),
            child: MemberSwitcherButton(),
          ),
        ],
      ),
      body: current == null
          ? const _NoMemberView()
          : _TrendMetricsList(memberId: current.id),
    );
  }
}

class _TrendMetricsList extends ConsumerWidget {
  const _TrendMetricsList({required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final async = ref.watch(trendMetricsProvider(memberId));

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error is ApiException ? error.message : '加载趋势指标失败，请稍后重试',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('trend_metrics_retry_button'),
                onPressed: () => ref.invalidate(trendMetricsProvider(memberId)),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (metrics) {
        if (metrics.isEmpty) {
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(trendMetricsProvider(memberId));
              try {
                await ref.read(trendMetricsProvider(memberId).future);
              } catch (_) {
                // 错误态由 async.when 展示
              }
            },
            child: ListView(
              key: const Key('trend_metrics_empty'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 96),
                Icon(
                  Icons.show_chart,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  '暂无可查看趋势的指标',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  '先在健康记录中选择标准指标并录入一次数值，这里就会出现对应的趋势图。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  key: const Key('trend_metrics_go_records_button'),
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('返回健康记录'),
                ),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(trendMetricsProvider(memberId));
            try {
              await ref.read(trendMetricsProvider(memberId).future);
            } catch (_) {
              // 错误态由 async.when 展示
            }
          },
          child: ListView.separated(
            key: const Key('trend_metrics_list'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: metrics.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) =>
                _MetricCard(summary: metrics[index]),
          ),
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.summary});

  final TrendMetricSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final flagLabel = summary.latestFlagLabel;
    return Card(
      key: Key('trend_metric_${summary.code}'),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: const Icon(Icons.show_chart),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(summary.name, overflow: TextOverflow.ellipsis),
            ),
            if (summary.category != null &&
                summary.category!.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                summary.category!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(
              '最近：${summary.latestValueDisplay}'
              '${flagLabel.isEmpty ? '' : ' · $flagLabel'}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: summary.isAbnormal ? scheme.error : null,
                fontWeight: summary.isAbnormal ? FontWeight.w600 : null,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${formatRecordOccurredAt(summary.latestAt)} · 共 ${summary.pointCount} 次记录',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(
          '/records/trend/${Uri.encodeComponent(summary.code)}',
        ),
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
              key: const Key('trend_choose_member_button'),
              onPressed: () => context.push('/members'),
              child: const Text('去管理成员'),
            ),
          ],
        ),
      ),
    );
  }
}
