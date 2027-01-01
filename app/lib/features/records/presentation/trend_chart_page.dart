import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../data/trend_repository.dart';
import '../domain/record.dart';
import '../domain/trend.dart';

/// 某指标的折线趋势图页：折线 + 参考区间带 + 全部记录列表。
class TrendChartPage extends ConsumerWidget {
  const TrendChartPage({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('指标趋势')),
      body: current == null
          ? const _NoMemberView()
          : _TrendSeriesView(memberId: current.id, code: code),
    );
  }
}

class _TrendSeriesView extends ConsumerWidget {
  const _TrendSeriesView({required this.memberId, required this.code});

  final String memberId;
  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final arg = (memberId: memberId, code: code);
    final async = ref.watch(trendSeriesProvider(arg));

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error is ApiException ? error.message : '加载趋势数据失败，请稍后重试',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('trend_series_retry_button'),
                onPressed: () => ref.invalidate(trendSeriesProvider(arg)),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ),
      data: (series) {
        if (series.points.isEmpty) {
          return Center(
            key: const Key('trend_empty_view'),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.show_chart,
                    size: 48,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text('暂无「${series.name}」的记录',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    '先在健康记录中录入一次该指标，再来查看变化趋势。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(trendSeriesProvider(arg));
            try {
              await ref.read(trendSeriesProvider(arg).future);
            } catch (_) {
              // 错误态由 async.when 展示
            }
          },
          child: ListView(
            key: const Key('trend_series_scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _SeriesHeader(series: series),
              const SizedBox(height: 12),
              Card(
                key: const Key('trend_chart_card'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 16, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 240,
                        child: TrendLineChart(
                          key: const Key('trend_line_chart'),
                          series: series,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _ChartLegend(series: series),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (series.reference != null)
                _ReferenceCard(series: series),
              if (series.points.length == 1) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('trend_single_point_hint'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '再记录一次「${series.name}」，就能看到数值变化趋势。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
              if (series.skippedPoints > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '有 ${series.skippedPoints} 条记录因单位无法统一换算，未在图中显示。',
                  key: const Key('trend_skipped_hint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                '全部记录（${series.points.length}）',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              for (var i = 0; i < series.points.length; i++)
                _PointTile(
                  index: i,
                  point: series.points[i],
                  unit: series.unit,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SeriesHeader extends StatelessWidget {
  const _SeriesHeader({required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = series.unit?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                series.name,
                key: const Key('trend_series_name'),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (series.category != null &&
                series.category!.trim().isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                series.category!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
        if (unit != null && unit.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '单位：$unit',
            key: const Key('trend_unit_text'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (series.hasConvertedPoints) ...[
          const SizedBox(height: 4),
          Text(
            '不同记录的单位已统一换算为${unit == null || unit.isEmpty ? '默认单位' : ' $unit'}。',
            key: const Key('trend_unit_converted_hint'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend({required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unit = series.unit?.trim();
    final ref = series.reference;
    final items = <Widget>[
      _LegendDot(color: scheme.primary, label: '正常'),
      _LegendDot(color: scheme.error, label: '偏高/偏低'),
    ];
    if (ref != null && ref.hasBand) {
      items.add(
        _LegendBox(
          color: scheme.primary.withValues(alpha: 0.14),
          label: '参考范围${ref.textDisplay.isEmpty ? '' : ' ${ref.textDisplay}'}'
              '${unit == null || unit.isEmpty ? '' : ' $unit'}',
        ),
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _LegendBox extends StatelessWidget {
  const _LegendBox({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ReferenceCard extends StatelessWidget {
  const _ReferenceCard({required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ref = series.reference!;
    final unit = series.unit?.trim();
    final sourceLabel = ref.isFromRecord ? '记录中的参考范围' : '标准词典默认范围';
    return Card(
      key: const Key('trend_reference_card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.straighten, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '参考范围：${ref.textDisplay}'
                    '${unit == null || unit.isEmpty ? '' : ' $unit'}',
                    key: const Key('trend_reference_text'),
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ref.isFromRecord
                        ? '来自记录中保存的参考范围，报告印刷值优先（$sourceLabel）'
                        : '记录中无参考范围，使用标准词典默认值（$sourceLabel）',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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

class _PointTile extends StatelessWidget {
  const _PointTile({
    required this.index,
    required this.point,
    required this.unit,
  });

  final int index;
  final TrendPoint point;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final parts = <String>[
      formatRecordOccurredAt(point.occurredAt),
      if (point.recordType > 0) RecordTypes.label(point.recordType),
      if (point.converted &&
          point.sourceUnit != null &&
          point.sourceUnit!.trim().isNotEmpty)
        '由 ${point.sourceUnit} 换算',
    ];
    final flagLabel = point.flagLabel;
    final unitText = unit?.trim();
    return Card(
      key: Key('trend_point_$index'),
      child: ListTile(
        leading: Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.only(top: 14),
          decoration: BoxDecoration(
            color: point.isAbnormal ? scheme.error : scheme.primary,
            shape: BoxShape.circle,
          ),
        ),
        title: Text(
          '${point.valueDisplay}${unitText == null || unitText.isEmpty ? '' : ' $unitText'}',
          style: theme.textTheme.titleMedium?.copyWith(
            color: point.isAbnormal ? scheme.error : null,
            fontWeight: point.isAbnormal ? FontWeight.w600 : null,
          ),
        ),
        subtitle: Text(
          parts.join(' · '),
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        trailing: flagLabel.isEmpty
            ? null
            : Text(
                flagLabel,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: point.isAbnormal ? scheme.error : scheme.primary,
                ),
              ),
      ),
    );
  }
}

/// 折线趋势图：数据点按时间升序排列，异常点标红，叠加参考区间带。
class TrendLineChart extends StatelessWidget {
  const TrendLineChart({super.key, required this.series});

  final TrendSeries series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final points = series.points;
    final reference = series.reference;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].valueNum),
    ];

    final yValues = <double>[
      ...points.map((p) => p.valueNum),
      if (reference?.min != null) reference!.min!,
      if (reference?.max != null) reference!.max!,
    ];
    final dataMin = yValues.reduce(math.min);
    final dataMax = yValues.reduce(math.max);
    var span = dataMax - dataMin;
    if (span <= 0) {
      span = dataMax.abs() > 0 ? dataMax.abs() * 0.2 : 1;
    }
    final pad = span * 0.18;
    var minY = dataMin - pad;
    final maxY = dataMax + pad;
    if (dataMin >= 0 && minY < 0) minY = 0;
    final yStep = _niceStep((maxY - minY) / 4);

    final maxX = points.length <= 1 ? 1.0 : (points.length - 1).toDouble();
    final labelStep = points.length <= 4 ? 1 : (points.length / 4).ceil();
    final dotColors = [
      for (final point in points)
        point.isAbnormal ? scheme.error : scheme.primary,
    ];
    final unitText = series.unit?.trim();
    final unitSuffix =
        unitText == null || unitText.isEmpty ? '' : ' $unitText';

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: minY,
        maxY: maxY,
        clipData: const FlClipData.all(),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yStep,
          getDrawingHorizontalLine: (value) => FlLine(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 52,
              interval: yStep,
              getTitlesWidget: (value, meta) => SideTitleWidget(
                meta: meta,
                child: Text(
                  _formatAxisValue(value),
                  style: labelStyle,
                ),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final index = value.round();
                if ((value - index).abs() > 1e-6) return const SizedBox.shrink();
                if (index < 0 || index >= points.length) {
                  return const SizedBox.shrink();
                }
                if (index % labelStep != 0 && index != points.length - 1) {
                  return const SizedBox.shrink();
                }
                return SideTitleWidget(
                  meta: meta,
                  space: 6,
                  child: Text(
                    formatTrendShortDate(points[index].occurredAt),
                    style: labelStyle,
                  ),
                );
              },
            ),
          ),
        ),
        rangeAnnotations: reference != null && reference.hasBand
            ? RangeAnnotations(
                horizontalRangeAnnotations: [
                  HorizontalRangeAnnotation(
                    y1: reference.min!,
                    y2: reference.max!,
                    color: scheme.primary.withValues(alpha: 0.12),
                  ),
                ],
              )
            : const RangeAnnotations(),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: false,
            color: scheme.primary,
            barWidth: 2.5,
            isStrokeCapRound: true,
            belowBarData: BarAreaData(show: false),
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                radius: 4.5,
                color: index < dotColors.length
                    ? dotColors[index]
                    : scheme.primary,
                strokeWidth: 1.5,
                strokeColor: scheme.surface,
              ),
            ),
          ),
        ],
        lineTouchData: LineTouchData(
          enabled: true,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => scheme.inverseSurface,
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((touched) {
                final index = touched.spotIndex;
                if (index < 0 || index >= points.length) return null;
                final point = points[index];
                final lines = <String>[
                  '${formatTrendShortDate(point.occurredAt)}  '
                      '${point.valueDisplay}$unitSuffix',
                  if (point.flagLabel.isNotEmpty) point.flagLabel,
                ];
                return LineTooltipItem(
                  lines.join('\n'),
                  theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onInverseSurface,
                      ) ??
                      TextStyle(color: scheme.onInverseSurface),
                );
              }).toList();
            },
          ),
        ),
      ),
    );
  }
}

double _niceStep(double raw) {
  if (raw <= 0 || !raw.isFinite) return 1;
  final exponent = (math.log(raw) / math.ln10).floor();
  final fraction = raw / math.pow(10, exponent);
  double niceFraction;
  if (fraction <= 1) {
    niceFraction = 1;
  } else if (fraction <= 2) {
    niceFraction = 2;
  } else if (fraction <= 5) {
    niceFraction = 5;
  } else {
    niceFraction = 10;
  }
  return niceFraction * math.pow(10, exponent).toDouble();
}

String _formatAxisValue(double value) {
  if ((value - value.roundToDouble()).abs() < 1e-9) {
    return value.round().toString();
  }
  final abs = value.abs();
  if (abs >= 100) return value.toStringAsFixed(0);
  if (abs >= 10) return value.toStringAsFixed(1);
  if (abs >= 1) {
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class _NoMemberView extends StatelessWidget {
  const _NoMemberView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('请先选择或添加健康成员'),
      ),
    );
  }
}
