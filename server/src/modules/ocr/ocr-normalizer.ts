import { isValidDateOnly } from '../members/member-date.js';
import { parseAliases } from '../metrics/metrics.service.js';
import {
  normalizeRecordItem,
  type NormalizerMember,
  type NormalizerMetric,
} from '../records/record-item-normalizer.js';
import type {
  OcrRawItem,
  OcrRawResult,
  OcrResultItem,
  OcrTaskResult,
} from './ocr.types.js';

/** 置信度归一化到 0~1；缺失时取 0.5（偏低，确认页会高亮提示核对） */
export function normalizeConfidence(value: unknown): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) return 0.5;
  return Math.min(1, Math.max(0, value));
}

/**
 * 指标名模糊匹配标准词典：先编码/名称/别名精确（忽略大小写），再包含匹配（取最长命中）。
 * 匹配不到返回 null（按自定义指标保存）。
 */
export function matchMetricForOcr(
  rawName: string,
  metrics: readonly NormalizerMetric[],
): NormalizerMetric | null {
  const needle = rawName.trim().toLowerCase();
  if (needle.length === 0) return null;
  for (const metric of metrics) {
    const terms = [metric.code, metric.name, ...parseAliases(metric.aliases)]
      .map((term) => term.trim().toLowerCase())
      .filter((term) => term.length > 0);
    if (terms.includes(needle)) return metric;
  }
  if (needle.length < 2) return null;
  let best: { metric: NormalizerMetric; len: number } | null = null;
  for (const metric of metrics) {
    const terms = [metric.name, ...parseAliases(metric.aliases)]
      .map((term) => term.trim().toLowerCase())
      .filter((term) => term.length >= 2);
    for (const term of terms) {
      if (needle.includes(term) || term.includes(needle)) {
        if (!best || term.length > best.len) {
          best = { metric, len: term.length };
        }
      }
    }
  }
  return best?.metric ?? null;
}

/**
 * 标准化识别结果：
 * - 指标项：匹配词典 → 复用手工录入同一套标准化（印刷参考范围优先、单位换算、自动 ↑↓ 标记）
 * - 无法形成有效指标项（缺名称或数值）的条目跳过
 * - 顶层字段（医院/科室/医生/日期等）做基础清洗，沿用识别置信度
 */
export function normalizeOcrResult(
  recordType: number,
  raw: OcrRawResult,
  member: NormalizerMember,
  metrics: readonly NormalizerMetric[],
  now: Date = new Date(),
): OcrTaskResult {
  const items: OcrResultItem[] = [];
  for (const rawItem of raw.items ?? []) {
    const item = normalizeOcrItem(rawItem, member, metrics, now);
    if (item) items.push(item);
  }
  const extra = normalizeExtra(raw.extra);
  return {
    recordType,
    title: trimOrNull(raw.title),
    occurredAt: normalizeDateOnly(raw.occurredAt),
    facility: trimOrNull(raw.facility),
    department: trimOrNull(raw.department),
    doctor: trimOrNull(raw.doctor),
    diagnosis: trimOrNull(raw.diagnosis),
    notes: trimOrNull(raw.notes),
    extra,
    fieldConfidence: normalizeFieldConfidence(raw.fieldConfidence),
    items,
  };
}

function normalizeOcrItem(
  rawItem: OcrRawItem,
  member: NormalizerMember,
  metrics: readonly NormalizerMetric[],
  now: Date,
): OcrResultItem | null {
  const displayName = (rawItem.name ?? rawItem.rawName ?? '').trim();
  if (displayName.length === 0) return null;
  const rawName = (rawItem.rawName ?? displayName).trim();
  const metric = matchMetricForOcr(displayName, metrics);
  try {
    const normalized = normalizeRecordItem(
      {
        ...(metric ? { metricId: metric.id.toString() } : {}),
        rawName,
        name: metric ? metric.name : displayName,
        valueNum: rawItem.valueNum ?? null,
        valueText: rawItem.valueText ?? null,
        unit: rawItem.unit ?? null,
        refMin: rawItem.refMin ?? null,
        refMax: rawItem.refMax ?? null,
        refText: rawItem.refText ?? null,
      },
      metric,
      member,
      now,
    );
    return {
      metricId: normalized.metricId == null ? null : normalized.metricId.toString(),
      rawName: normalized.rawName,
      name: normalized.name,
      category: normalized.category,
      valueNum: normalized.valueNum,
      valueText: normalized.valueText,
      unit: normalized.unit,
      refMin: normalized.refMin,
      refMax: normalized.refMax,
      refText: normalized.refText,
      flag: normalized.flag,
      confidence: normalizeConfidence(rawItem.confidence),
    };
  } catch {
    // 缺少数值/结果等无效条目直接跳过，不阻塞整份结果
    return null;
  }
}

function trimOrNull(value: string | null | undefined): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
}

function normalizeDateOnly(value: string | null | undefined): string | null {
  if (typeof value !== 'string') return null;
  const trimmed = value.trim();
  if (!isValidDateOnly(trimmed)) return null;
  return trimmed;
}

function normalizeExtra(
  value: Record<string, unknown> | null | undefined,
): Record<string, unknown> | null {
  if (value == null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  const cleaned: Record<string, unknown> = {};
  for (const [key, entry] of Object.entries(value)) {
    if (entry == null) continue;
    if (typeof entry === 'string') {
      const trimmed = entry.trim();
      if (trimmed.length > 0) cleaned[key] = trimmed;
    } else if (
      (typeof entry === 'number' && Number.isFinite(entry)) ||
      typeof entry === 'boolean'
    ) {
      cleaned[key] = String(entry);
    }
  }
  return Object.keys(cleaned).length > 0 ? cleaned : null;
}

function normalizeFieldConfidence(
  value: Record<string, number> | undefined,
): Record<string, number> {
  const result: Record<string, number> = {};
  if (!value) return result;
  for (const [key, entry] of Object.entries(value)) {
    result[key] = normalizeConfidence(entry);
  }
  return result;
}
