import {
  BadRequestException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { Metric } from '../../generated/prisma/client.js';
import {
  parseConversions,
  parseRefRules,
} from '../metrics/metrics.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  computeFlag,
  resolveRefRule,
  round4,
  type NormalizerMember,
} from './record-item-normalizer.js';

export interface TrendPoint {
  recordId: string;
  recordType: number;
  recordTitle: string | null;
  occurredAt: string;
  valueNum: number;
  unit: string | null;
  sourceUnit: string | null;
  converted: boolean;
  refMin: number | null;
  refMax: number | null;
  refText: string | null;
  flag: number | null;
}

export interface TrendReference {
  min: number | null;
  max: number | null;
  text: string | null;
  /** record = 记录中保存的参考范围（报告印刷值优先）；metric_default = 词典按成员性别年龄匹配的默认范围 */
  source: 'record' | 'metric_default';
}

export interface TrendMetricInfo {
  code: string;
  name: string;
  category: string | null;
  defaultUnit: string | null;
  isTrendable: boolean;
}

export interface MetricSeries {
  metric: TrendMetricInfo;
  /** 所有点统一换算后的单位（通常是词典默认单位） */
  unit: string | null;
  points: TrendPoint[];
  reference: TrendReference | null;
  /** 因单位无法换算到统一单位而跳过的记录条数 */
  skippedPoints: number;
}

export interface TrendMetricSummary {
  code: string;
  name: string;
  category: string | null;
  unit: string | null;
  pointCount: number;
  latestValue: number;
  latestFlag: number | null;
  latestAt: string;
}

interface TrendItemRow {
  id: bigint;
  valueNum: unknown;
  unit: string | null;
  refMin: unknown;
  refMax: unknown;
  refText: string | null;
  flag: number | null;
  record: {
    id: bigint;
    type: number;
    title: string | null;
    occurredAt: Date;
  };
}

interface BuiltSeriesPoints {
  unit: string | null;
  points: TrendPoint[];
  skippedPoints: number;
}

@Injectable()
export class TrendService {
  constructor(private readonly prisma: PrismaService) {}

  /**
   * 某成员有数值数据的可画趋势指标列表（仅词典内 isTrendable 指标）。
   * 按最近一次记录时间倒序，供趋势页选择指标。
   */
  async listMetrics(memberId: bigint): Promise<TrendMetricSummary[]> {
    const items = await this.prisma.recordItem.findMany({
      where: {
        metricId: { not: null },
        valueNum: { not: null },
        record: { memberId, deletedAt: null },
      },
      include: {
        metric: true,
        record: {
          select: { id: true, type: true, title: true, occurredAt: true },
        },
      },
    });

    const grouped = new Map<
      string,
      { metric: Metric; items: TrendItemRow[] }
    >();
    for (const item of items) {
      if (!item.metric || !item.metric.isTrendable) continue;
      const key = item.metric.id.toString();
      const entry = grouped.get(key);
      if (entry) {
        entry.items.push(item);
      } else {
        grouped.set(key, { metric: item.metric, items: [item] });
      }
    }

    const summaries: TrendMetricSummary[] = [];
    for (const { metric, items: groupItems } of grouped.values()) {
      const built = buildSeriesPoints(groupItems, metric);
      if (built.points.length === 0) continue;
      const latest = built.points[built.points.length - 1];
      summaries.push({
        code: metric.code,
        name: metric.name,
        category: metric.category,
        unit: built.unit,
        pointCount: built.points.length,
        latestValue: latest.valueNum,
        latestFlag: latest.flag,
        latestAt: latest.occurredAt,
      });
    }

    summaries.sort((a, b) => {
      const byTime = b.latestAt.localeCompare(a.latestAt);
      if (byTime !== 0) return byTime;
      return a.name.localeCompare(b.name, 'zh-CN');
    });
    return summaries;
  }

  /**
   * 某成员某指标的时间序列：按记录时间升序、数值统一换算到词典默认单位；
   * 参考区间带优先取最近一条带印刷参考范围的点，否则回退词典默认范围。
   */
  async getSeries(
    member: Pick<NormalizerMember, 'gender' | 'birthDate'> & { id: bigint },
    code: string,
  ): Promise<MetricSeries> {
    const metric = await this.prisma.metric.findUnique({
      where: { code: code.trim() },
    });
    if (!metric) {
      throw new NotFoundException({
        code: 'METRIC_NOT_FOUND',
        message: '指标不存在',
      });
    }
    if (!metric.isTrendable) {
      throw new BadRequestException({
        code: 'METRIC_NOT_TRENDABLE',
        message: '该指标不支持趋势图',
      });
    }

    const items = await this.prisma.recordItem.findMany({
      where: {
        metricId: metric.id,
        valueNum: { not: null },
        record: { memberId: member.id, deletedAt: null },
      },
      include: {
        record: {
          select: { id: true, type: true, title: true, occurredAt: true },
        },
      },
    });
    const built = buildSeriesPoints(items, metric);
    return {
      metric: toMetricInfo(metric),
      unit: built.unit,
      points: built.points,
      reference: resolveReference(built.points, metric, member),
      skippedPoints: built.skippedPoints,
    };
  }
}

function toMetricInfo(metric: Metric): TrendMetricInfo {
  return {
    code: metric.code,
    name: metric.name,
    category: metric.category,
    defaultUnit: metric.defaultUnit,
    isTrendable: metric.isTrendable,
  };
}

/** 按记录时间升序（同时间按条目 id 升序）排序，避免依赖数据库对关联字段排序的支持 */
function sortItemsAsc(items: readonly TrendItemRow[]): TrendItemRow[] {
  return [...items].sort((a, b) => {
    const timeDiff =
      a.record.occurredAt.getTime() - b.record.occurredAt.getTime();
    if (timeDiff !== 0) return timeDiff;
    if (a.id === b.id) return 0;
    return a.id < b.id ? -1 : 1;
  });
}

function pickTargetUnit(
  items: readonly TrendItemRow[],
  metric: Metric,
): string | null {
  const defaultUnit = metric.defaultUnit?.trim();
  if (defaultUnit) return defaultUnit;
  const counts = new Map<string, { count: number; lastIndex: number }>();
  items.forEach((item, index) => {
    const unit = item.unit?.trim();
    if (!unit) return;
    const entry = counts.get(unit);
    if (entry) {
      entry.count += 1;
      entry.lastIndex = index;
    } else {
      counts.set(unit, { count: 1, lastIndex: index });
    }
  });
  let best: { unit: string; count: number; lastIndex: number } | null = null;
  for (const [unit, entry] of counts.entries()) {
    if (
      !best ||
      entry.count > best.count ||
      (entry.count === best.count && entry.lastIndex > best.lastIndex)
    ) {
      best = { unit, count: entry.count, lastIndex: entry.lastIndex };
    }
  }
  return best?.unit ?? null;
}

function buildSeriesPoints(
  rawItems: readonly TrendItemRow[],
  metric: Metric,
): BuiltSeriesPoints {
  const items = sortItemsAsc(rawItems);
  const unit = pickTargetUnit(items, metric);
  const conversions = parseConversions(metric.conversions);
  const points: TrendPoint[] = [];
  let skippedPoints = 0;

  for (const item of items) {
    const rawValue = toNumberOrNull(item.valueNum);
    if (rawValue == null) continue;
    const sourceUnit = item.unit?.trim() || null;
    let factor: number | null = 1;
    if (unit !== null && sourceUnit !== null && sourceUnit !== unit) {
      const converted = conversions[sourceUnit];
      factor =
        typeof converted === 'number' && converted > 0 ? converted : null;
    }
    if (factor === null) {
      skippedPoints += 1;
      continue;
    }
    const valueNum = round4(rawValue * factor);
    const rawRefMin = toNumberOrNull(item.refMin);
    const rawRefMax = toNumberOrNull(item.refMax);
    const refMin = rawRefMin == null ? null : round4(rawRefMin * factor);
    const refMax = rawRefMax == null ? null : round4(rawRefMax * factor);
    const computedRefText = formatRangeText(refMin, refMax) || null;
    const refText =
      factor === 1
        ? item.refText?.trim() || computedRefText
        : computedRefText || item.refText?.trim() || null;
    points.push({
      recordId: item.record.id.toString(),
      recordType: item.record.type,
      recordTitle: item.record.title,
      occurredAt: item.record.occurredAt.toISOString(),
      valueNum,
      unit,
      sourceUnit,
      converted: factor !== 1,
      refMin,
      refMax,
      refText,
      flag: item.flag ?? computeFlag(valueNum, refMin, refMax),
    });
  }
  return { unit, points, skippedPoints };
}

function resolveReference(
  points: readonly TrendPoint[],
  metric: Metric,
  member: NormalizerMember,
): TrendReference | null {
  // 取最近一条带参考范围的点（记录中的范围：报告印刷值优先，无印刷值时已回退词典默认值）
  for (let i = points.length - 1; i >= 0; i--) {
    const point = points[i];
    if (point.refMin == null && point.refMax == null) continue;
    return {
      min: point.refMin,
      max: point.refMax,
      text: point.refText,
      source: 'record',
    };
  }
  const rule = resolveRefRule(parseRefRules(metric.refRules), member);
  if (rule) {
    const min = rule.min == null ? null : round4(rule.min);
    const max = rule.max == null ? null : round4(rule.max);
    return {
      min,
      max,
      text: rule.text || formatRangeText(min, max),
      source: 'metric_default',
    };
  }
  return null;
}

function formatRangeText(min: number | null, max: number | null): string {
  if (min != null && max != null) return `${formatNum(min)}–${formatNum(max)}`;
  if (max != null) return `<${formatNum(max)}`;
  if (min != null) return `≥${formatNum(min)}`;
  return '';
}

function formatNum(value: number): string {
  let text = value.toFixed(4);
  text = text.replace(/0+$/, '');
  text = text.replace(/\.$/, '');
  return text;
}

function toNumberOrNull(value: unknown): number | null {
  if (value == null) return null;
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : null;
  }
  if (
    typeof value === 'object' &&
    typeof (value as { toNumber?: unknown }).toNumber === 'function'
  ) {
    const num = (value as { toNumber(): number }).toNumber();
    return Number.isFinite(num) ? num : null;
  }
  const num = Number(value);
  return Number.isFinite(num) ? num : null;
}
