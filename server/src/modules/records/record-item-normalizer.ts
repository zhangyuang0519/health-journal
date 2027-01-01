import { BadRequestException } from '@nestjs/common';
import { ageInYears } from '../members/member-date.js';
import {
  parseConversions,
  parseRefRules,
  type PublicMetricRefRule,
} from '../metrics/metrics.service.js';

export interface NormalizerMember {
  gender: number;
  birthDate: Date | null;
}

export interface NormalizerMetric {
  id: bigint;
  code: string;
  name: string;
  category: string | null;
  defaultUnit: string | null;
  conversions: unknown;
  refRules: unknown;
  /** 别名列表（JSON 字符串数组，仅 OCR 指标名匹配使用，可缺省） */
  aliases?: unknown;
}

export interface RecordItemInput {
  metricId?: string | null;
  rawName?: string | null;
  name?: string | null;
  category?: string | null;
  valueNum?: number | null;
  valueText?: string | null;
  unit?: string | null;
  refMin?: number | null;
  refMax?: number | null;
  refText?: string | null;
}

export interface NormalizedRecordItem {
  metricId: bigint | null;
  rawName: string | null;
  name: string;
  category: string | null;
  valueNum: number | null;
  valueText: string | null;
  unit: string | null;
  refMin: number | null;
  refMax: number | null;
  refText: string | null;
  flag: number | null;
}

export const FLAG_NORMAL = 0;
export const FLAG_HIGH = 1;
export const FLAG_LOW = 2;
export const FLAG_ABNORMAL = 3;

/** DECIMAL(12,4) 取 4 位小数，避免浮点误差 */
export function round4(value: number): number {
  return Math.round(value * 10000) / 10000;
}

/** 根据成员性别与年龄从参考范围规则中选一条最匹配的规则；匹配不到返回 null */
export function resolveRefRule(
  rules: readonly PublicMetricRefRule[],
  member: NormalizerMember,
  now: Date = new Date(),
): PublicMetricRefRule | null {
  if (rules.length === 0) return null;
  const sex =
    member.gender === 1 ? 'male' : member.gender === 2 ? 'female' : null;
  const age = member.birthDate ? ageInYears(member.birthDate, now) : null;

  const candidates = rules.filter((rule) => {
    if (rule.sex !== 'all') {
      if (sex === null || rule.sex !== sex) return false;
    }
    if (age !== null && (age < rule.ageMin || age > rule.ageMax)) return false;
    return true;
  });
  if (candidates.length === 0) return null;

  // 性别特异规则优先于 all；其次年龄区间更窄的优先；再按原始顺序
  const sorted = [...candidates].sort((a, b) => {
    const sexRank = (rule: PublicMetricRefRule) =>
      sex !== null && rule.sex === sex ? 0 : 1;
    const bySex = sexRank(a) - sexRank(b);
    if (bySex !== 0) return bySex;
    return a.ageMax - a.ageMin - (b.ageMax - b.ageMin);
  });
  return sorted[0] ?? null;
}

/** 数值与参考范围比对：0 正常 / 1 偏高 / 2 偏低；无法判定返回 null */
export function computeFlag(
  valueNum: number | null | undefined,
  refMin: number | null | undefined,
  refMax: number | null | undefined,
): number | null {
  if (valueNum == null || !Number.isFinite(valueNum)) return null;
  const hasMin = refMin != null && Number.isFinite(refMin);
  const hasMax = refMax != null && Number.isFinite(refMax);
  if (!hasMin && !hasMax) return null;
  if (hasMin && valueNum < (refMin as number)) return FLAG_LOW;
  if (hasMax && valueNum > (refMax as number)) return FLAG_HIGH;
  return FLAG_NORMAL;
}

/**
 * 标准化一条手录指标项：
 * - 有参考范围（报告印刷值）时优先使用，不用词典默认值覆盖
 * - 未提供参考范围时，按成员性别/年龄匹配词典 refRules
 * - 单位可换算且未提供印刷范围时，换算到词典默认单位后再比对
 * - 数值型按参考范围自动计算 flag（↑ 偏高 / ↓ 偏低 / 正常），非数值型不臆测
 */
export function normalizeRecordItem(
  input: RecordItemInput,
  metric: NormalizerMetric | null,
  member: NormalizerMember,
  now: Date = new Date(),
): NormalizedRecordItem {
  const name = (input.name ?? '').trim() || metric?.name || '';
  if (name.length === 0) {
    throw new BadRequestException({
      code: 'RECORD_ITEM_NAME_REQUIRED',
      message: '指标项需填写名称或选择标准指标',
    });
  }
  const valueNum = input.valueNum == null ? null : round4(input.valueNum);
  const valueText = (input.valueText ?? '').trim() || null;
  if (valueNum == null && valueText == null) {
    throw new BadRequestException({
      code: 'RECORD_ITEM_VALUE_REQUIRED',
      message: `请填写「${name}」的数值或结果`,
    });
  }

  const rawName = (input.rawName ?? '').trim() || name;
  const category = (input.category ?? '').trim() || metric?.category || null;
  let unit = (input.unit ?? '').trim() || metric?.defaultUnit || null;

  const explicitRefs = input.refMin != null || input.refMax != null;
  const rule = metric
    ? resolveRefRule(parseRefRules(metric.refRules), member, now)
    : null;

  let normalizedValueNum = valueNum;
  let convertedToDefault = false;
  if (
    metric &&
    normalizedValueNum != null &&
    unit != null &&
    metric.defaultUnit != null &&
    unit !== metric.defaultUnit &&
    !explicitRefs
  ) {
    const conversions = parseConversions(metric.conversions);
    const factor = conversions[unit];
    if (typeof factor === 'number' && factor > 0) {
      normalizedValueNum = round4(normalizedValueNum * factor);
      unit = metric.defaultUnit;
      convertedToDefault = true;
    }
  }

  const canApplyRule =
    rule != null &&
    (unit == null ||
      (metric?.defaultUnit != null && unit === metric.defaultUnit) ||
      convertedToDefault);

  let refMin: number | null;
  let refMax: number | null;
  let refText: string | null;
  if (explicitRefs) {
    // 报告上印刷的参考范围优先，不被词典默认值覆盖
    refMin = input.refMin == null ? null : round4(input.refMin);
    refMax = input.refMax == null ? null : round4(input.refMax);
    refText = (input.refText ?? '').trim() || null;
  } else if (canApplyRule && rule) {
    refMin = rule.min == null ? null : round4(rule.min);
    refMax = rule.max == null ? null : round4(rule.max);
    refText = (input.refText ?? '').trim() || rule.text || null;
  } else {
    refMin = null;
    refMax = null;
    refText = (input.refText ?? '').trim() || null;
  }

  return {
    metricId: metric ? metric.id : null,
    rawName,
    name,
    category,
    valueNum: normalizedValueNum,
    valueText,
    unit,
    refMin,
    refMax,
    refText,
    flag: computeFlag(normalizedValueNum, refMin, refMax),
  };
}
