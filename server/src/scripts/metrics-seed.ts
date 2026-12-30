import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export type MetricSex = 'all' | 'male' | 'female';

export interface MetricRefRule {
  sex: MetricSex;
  ageMin: number;
  ageMax: number;
  min?: number;
  max?: number;
  text: string;
}

export interface MetricSeed {
  code: string;
  name: string;
  aliases: string[];
  category: string;
  defaultUnit: string | null;
  conversions: Record<string, number>;
  isTrendable: boolean;
  refRules: MetricRefRule[];
}

/**
 * 指标词典种子数据目录。
 * src/scripts 与编译后的 dist/scripts 处在同一层级，相对路径一致。
 */
export const METRICS_SEED_DIR = fileURLToPath(
  new URL('../../prisma/seed/metrics', import.meta.url),
);

const CODE_PATTERN = /^[A-Za-z0-9#%._-]+$/;
const SEXES: readonly string[] = ['all', 'male', 'female'];
/** AGENTS.md §5 医疗文案红线禁用词（指标名/别名/参考范围说明中也不得出现） */
export const BANNED_WORDS = [
  '问诊',
  '诊断',
  '治疗',
  '治愈',
  '筛查',
  '评估患病风险',
] as const;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function loadMetricsSeed(dir: string = METRICS_SEED_DIR): MetricSeed[] {
  const files = readdirSync(dir)
    .filter((file) => file.endsWith('.json'))
    .sort();
  const metrics: MetricSeed[] = [];
  for (const file of files) {
    const parsed: unknown = JSON.parse(
      readFileSync(path.join(dir, file), 'utf8'),
    );
    if (!Array.isArray(parsed)) {
      throw new Error(`${file}: 顶层应为指标数组`);
    }
    for (const item of parsed) {
      metrics.push(item as MetricSeed);
    }
  }
  return metrics;
}

/**
 * 校验词典数据的结构、唯一性与医疗文案红线。
 * 返回错误列表（空数组表示通过）。
 */
export function validateMetricsSeed(metrics: readonly unknown[]): string[] {
  const errors: string[] = [];
  if (metrics.length < 150 || metrics.length > 200) {
    errors.push(`指标条数应在 150~200 之间，当前 ${metrics.length}`);
  }

  const codes = new Set<string>();
  const names = new Set<string>();

  metrics.forEach((raw, index) => {
    const at = `#${index + 1}`;
    if (!isRecord(raw)) {
      errors.push(`${at}: 应为对象`);
      return;
    }
    const code = raw.code;
    const name = raw.name;
    if (typeof code !== 'string' || !CODE_PATTERN.test(code)) {
      errors.push(`${at}: code 非法（${String(code)}）`);
    } else if (codes.has(code)) {
      errors.push(`code 重复：${code}`);
    } else {
      codes.add(code);
    }
    if (typeof name !== 'string' || name.trim() === '') {
      errors.push(`${at}: name 缺失`);
    } else if (names.has(name)) {
      errors.push(`name 重复：${name}`);
    } else {
      names.add(name);
    }
    if (typeof raw.category !== 'string' || raw.category.trim() === '') {
      errors.push(`${at}: category 缺失`);
    }
    if (raw.defaultUnit !== null && typeof raw.defaultUnit !== 'string') {
      errors.push(`${at}: defaultUnit 应为 string 或 null`);
    }
    if (typeof raw.isTrendable !== 'boolean') {
      errors.push(`${at}: isTrendable 应为 boolean`);
    }
    if (Array.isArray(raw.aliases)) {
      const seen = new Set<string>();
      for (const alias of raw.aliases) {
        if (typeof alias !== 'string' || alias.trim() === '') {
          errors.push(`${at}: aliases 含空值`);
          continue;
        }
        const key = alias.toLowerCase();
        if (seen.has(key)) {
          errors.push(`${at}: aliases 内部重复（${alias}）`);
        }
        seen.add(key);
      }
    } else {
      errors.push(`${at}: aliases 应为数组`);
    }
    if (!isRecord(raw.conversions)) {
      errors.push(`${at}: conversions 应为对象`);
    } else {
      for (const [unit, factor] of Object.entries(raw.conversions)) {
        if (typeof factor !== 'number' || !Number.isFinite(factor) || factor <= 0) {
          errors.push(`${at}: conversions.${unit} 应为正数`);
        }
      }
    }
    if (!Array.isArray(raw.refRules)) {
      errors.push(`${at}: refRules 应为数组`);
    } else {
      for (const rule of raw.refRules) {
        if (!isRecord(rule)) {
          errors.push(`${at}: refRules 含非法项`);
          continue;
        }
        if (typeof rule.sex !== 'string' || !SEXES.includes(rule.sex)) {
          errors.push(`${at}: refRules.sex 非法（${String(rule.sex)}）`);
        }
        const ageMin = rule.ageMin;
        const ageMax = rule.ageMax;
        if (typeof ageMin !== 'number' || typeof ageMax !== 'number' || ageMin < 0 || ageMax <= ageMin) {
          errors.push(`${at}: refRules 年龄区间非法`);
        }
        const min = rule.min;
        const max = rule.max;
        if (min !== undefined && (typeof min !== 'number' || !Number.isFinite(min))) {
          errors.push(`${at}: refRules.min 应为数字`);
        }
        if (max !== undefined && (typeof max !== 'number' || !Number.isFinite(max))) {
          errors.push(`${at}: refRules.max 应为数字`);
        }
        if (typeof min === 'number' && typeof max === 'number' && min > max) {
          errors.push(`${at}: refRules.min > max`);
        }
        if (typeof rule.text !== 'string' || rule.text.trim() === '') {
          errors.push(`${at}: refRules.text 缺失`);
        }
      }
    }
    for (const word of BANNED_WORDS) {
      if (JSON.stringify(raw).includes(word)) {
        errors.push(`${at}（${String(code)}）: 含禁用词「${word}」`);
      }
    }
  });

  // 别名不能与其他指标重名/撞码（按小写比较）
  const aliasOwners = new Map<string, string>();
  metrics.forEach((raw) => {
    if (!isRecord(raw) || typeof raw.code !== 'string' || !Array.isArray(raw.aliases)) {
      return;
    }
    for (const alias of raw.aliases) {
      if (typeof alias !== 'string') continue;
      const key = alias.toLowerCase();
      const owner = aliasOwners.get(key);
      if (owner && owner !== raw.code) {
        errors.push(`别名冲突：「${alias}」同时属于 ${owner} 与 ${raw.code}`);
      } else {
        aliasOwners.set(key, raw.code);
      }
    }
  });
  for (const [alias, owner] of aliasOwners) {
    const codeOwner = [...codes].find((code) => code.toLowerCase() === alias);
    if (codeOwner && codeOwner !== owner) {
      errors.push(`别名「${alias}」与指标编码 ${codeOwner} 冲突（${owner}）`);
    }
  }

  return errors;
}
