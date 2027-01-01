import { Injectable } from '@nestjs/common';
import type { Metric } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';

export interface PublicMetricRefRule {
  sex: string;
  ageMin: number;
  ageMax: number;
  min?: number;
  max?: number;
  text: string;
}

export interface PublicMetric {
  id: string;
  code: string;
  name: string;
  aliases: string[];
  category: string | null;
  defaultUnit: string | null;
  conversions: Record<string, number>;
  isTrendable: boolean;
  refRules: PublicMetricRefRule[];
}

export const DEFAULT_METRIC_SEARCH_LIMIT = 20;
export const MAX_METRIC_SEARCH_LIMIT = 50;

@Injectable()
export class MetricsService {
  constructor(private readonly prisma: PrismaService) {}

  /**
   * 搜索标准指标词典。词典规模仅 150~200 条，直接内存过滤，避免对 JSON 别名做 SQL 模糊查询。
   * 排序：编码/名称/别名精确命中 → 前缀命中 → 包含命中；同分按 id 升序。
   */
  async search(
    q: string | undefined,
    limit: number = DEFAULT_METRIC_SEARCH_LIMIT,
  ): Promise<PublicMetric[]> {
    const rows = await this.prisma.metric.findMany({
      orderBy: { id: 'asc' },
    });
    const needle = (q ?? '').trim().toLowerCase();
    const cap = Math.min(
      Math.max(limit, 1),
      MAX_METRIC_SEARCH_LIMIT,
    );
    if (needle.length === 0) {
      return rows.slice(0, cap).map(toPublicMetric);
    }

    const matched: Array<{ row: Metric; score: number }> = [];
    for (const row of rows) {
      const score = matchScore(row, needle);
      if (score >= 0) matched.push({ row, score });
    }
    matched.sort((a, b) => a.score - b.score);
    return matched.slice(0, cap).map((entry) => toPublicMetric(entry.row));
  }
}

/** 0 精确 / 1 前缀 / 2 包含；无命中返回 -1 */
function matchScore(row: Metric, needle: string): number {
  const terms = [row.code, row.name, ...parseAliases(row.aliases)];
  let best = -1;
  for (const term of terms) {
    const value = term.trim().toLowerCase();
    if (value.length === 0) continue;
    let score = -1;
    if (value === needle) score = 0;
    else if (value.startsWith(needle)) score = 1;
    else if (value.includes(needle)) score = 2;
    if (score >= 0 && (best < 0 || score < best)) best = score;
    if (best === 0) break;
  }
  return best;
}

export function parseAliases(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.filter((item): item is string => typeof item === 'string');
}

export function parseConversions(value: unknown): Record<string, number> {
  if (value == null || typeof value !== 'object' || Array.isArray(value)) {
    return {};
  }
  const result: Record<string, number> = {};
  for (const [unit, factor] of Object.entries(value)) {
    if (typeof factor === 'number' && Number.isFinite(factor) && factor > 0) {
      result[unit] = factor;
    }
  }
  return result;
}

export function parseRefRules(value: unknown): PublicMetricRefRule[] {
  if (!Array.isArray(value)) return [];
  const rules: PublicMetricRefRule[] = [];
  for (const raw of value) {
    if (raw == null || typeof raw !== 'object' || Array.isArray(raw)) continue;
    const rule = raw as Record<string, unknown>;
    const sex = rule.sex;
    const ageMin = rule.ageMin;
    const ageMax = rule.ageMax;
    const text = rule.text;
    if (
      typeof sex !== 'string' ||
      typeof ageMin !== 'number' ||
      typeof ageMax !== 'number' ||
      typeof text !== 'string'
    ) {
      continue;
    }
    const min = rule.min;
    const max = rule.max;
    rules.push({
      sex,
      ageMin,
      ageMax,
      ...(typeof min === 'number' && Number.isFinite(min) ? { min } : {}),
      ...(typeof max === 'number' && Number.isFinite(max) ? { max } : {}),
      text,
    });
  }
  return rules;
}

export function toPublicMetric(metric: Metric): PublicMetric {
  return {
    id: metric.id.toString(),
    code: metric.code,
    name: metric.name,
    aliases: parseAliases(metric.aliases),
    category: metric.category,
    defaultUnit: metric.defaultUnit,
    conversions: parseConversions(metric.conversions),
    isTrendable: metric.isTrendable,
    refRules: parseRefRules(metric.refRules),
  };
}
