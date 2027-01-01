import { Injectable, NotFoundException } from '@nestjs/common';
import {
  MEMBER_CONTEXT_CACHE_TTL_SECONDS,
  memberContextCacheKey,
} from '../../common/utils/member-context-cache.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';
import {
  ageInYears,
  formatDateOnly,
  isUnder14,
} from '../members/member-date.js';

export type AgeGroup = 'adult' | 'elder' | 'child';

export interface MemberContext {
  memberId: bigint;
  name: string;
  age: number | null;
  ageGroup: AgeGroup;
  summary: string;
  /** 现有健康档案项简要列表（用于对话中提议“记入档案”时去重） */
  profileItems?: Array<{ type: number; name: string }>;
}

export const MAX_PROFILE_SUMMARY_CHARS = 800;

interface CachedContext {
  name: string;
  age: number | null;
  ageGroup: AgeGroup;
  summary: string;
  profileItems?: Array<{ type: number; name: string }>;
}

interface HealthItemLike {
  type: number;
  name: string;
  detail: unknown;
  notedAt: Date | null;
}

interface RecordItemLike {
  name: string;
  valueNum: unknown;
  valueText: string | null;
  unit: string | null;
  flag: number | null;
}

interface RecordLike {
  type: number;
  title: string | null;
  facility: string | null;
  department?: string | null;
  doctor?: string | null;
  diagnosis?: string | null;
  occurredAt: Date;
  items: RecordItemLike[];
}

const GENDER_LABELS: Record<number, string> = {
  1: '男',
  2: '女',
};

const HEALTH_TYPE_LABELS: Record<number, string> = {
  1: '过敏史',
  2: '慢性病',
  3: '长期用药',
  4: '手术史',
  5: '疫苗',
  6: '家族史',
};

const RECORD_TYPE_LABELS: Record<number, string> = {
  1: '体检报告',
  2: '就诊记录',
  3: '复诊提醒',
  4: '日常测量',
  5: '用药记录',
};

const DETAIL_FIELDS: Array<[string, string]> = [
  ['reaction', '反应'],
  ['dose', '剂量'],
  ['frequency', '频次'],
  ['hospital', '医院'],
  ['relation', '亲属关系'],
  ['note', '备注'],
];

/**
 * Context Builder（设计文档 3.3.3 / 4.5）：
 * 成员 → 档案摘要（≤ 800 字符），Redis 缓存 10 分钟；
 * 成员/档案项写操作时通过 invalidateMemberContext 主动失效。
 */
@Injectable()
export class ContextBuilder {
  constructor(
    private readonly prisma: PrismaService,
    private readonly redis: RedisService,
  ) {}

  async build(memberId: bigint): Promise<MemberContext> {
    const cached = await this.readCache(memberId);
    if (cached) {
      return { memberId, ...cached };
    }

    const member = await this.prisma.member.findFirst({
      where: { id: memberId, deletedAt: null },
    });
    if (!member) {
      throw new NotFoundException({
        code: 'MEMBER_NOT_FOUND',
        message: '成员不存在',
      });
    }

    const [healthItems, records] = await Promise.all([
      this.prisma.memberHealthItem.findMany({
        where: { memberId, deletedAt: null },
        orderBy: [{ type: 'asc' }, { id: 'asc' }],
        take: 80,
      }),
      this.prisma.record.findMany({
        where: {
          memberId,
          deletedAt: null,
          occurredAt: { gte: new Date(Date.now() - 90 * 24 * 60 * 60 * 1000) },
        },
        orderBy: { occurredAt: 'desc' },
        take: 5,
        include: { items: true },
      }),
    ]);

    const age = member.birthDate ? ageInYears(member.birthDate) : null;
    const ageGroup: AgeGroup =
      member.birthDate && isUnder14(member.birthDate)
        ? 'child'
        : age !== null && age >= 60
          ? 'elder'
          : 'adult';

    const summary = truncateSummary(
      buildProfileSummary({
        name: member.name,
        gender: member.gender,
        relation: member.relation,
        age,
        healthItems,
        records,
      }),
    );

    const context: CachedContext = {
      name: member.name,
      age,
      ageGroup,
      summary,
      profileItems: healthItems.map((item) => ({
        type: item.type,
        name: item.name,
      })),
    };
    await this.writeCache(memberId, context);
    return { memberId, ...context };
  }

  private async readCache(memberId: bigint): Promise<CachedContext | null> {
    try {
      const raw = await this.redis.client.get(memberContextCacheKey(memberId));
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Partial<CachedContext>;
      if (
        typeof parsed.name === 'string' &&
        typeof parsed.summary === 'string' &&
        (parsed.age === null || typeof parsed.age === 'number') &&
        (parsed.ageGroup === 'adult' ||
          parsed.ageGroup === 'elder' ||
          parsed.ageGroup === 'child')
      ) {
        return {
          name: parsed.name,
          age: parsed.age,
          ageGroup: parsed.ageGroup,
          summary: parsed.summary,
          profileItems: Array.isArray(parsed.profileItems)
            ? parsed.profileItems.filter(
                (item): item is { type: number; name: string } =>
                  !!item &&
                  typeof item === 'object' &&
                  typeof (item as { type?: unknown }).type === 'number' &&
                  typeof (item as { name?: unknown }).name === 'string',
              )
            : undefined,
        };
      }
      return null;
    } catch {
      return null;
    }
  }

  private async writeCache(
    memberId: bigint,
    context: CachedContext,
  ): Promise<void> {
    try {
      await this.redis.client.set(
        memberContextCacheKey(memberId),
        JSON.stringify(context),
        'EX',
        MEMBER_CONTEXT_CACHE_TTL_SECONDS,
      );
    } catch {
      // 缓存写失败不影响问答
    }
  }
}

function buildProfileSummary(input: {
  name: string;
  gender: number;
  relation: string | null;
  age: number | null;
  healthItems: HealthItemLike[];
  records: RecordLike[];
}): string {
  const { name, gender, relation, age, healthItems, records } = input;
  const lines: string[] = [];

  const genderLabel = GENDER_LABELS[gender] ?? '未知';
  const ageLabel = age === null ? '未知' : `${age} 岁`;
  lines.push(`称呼：${name}  性别：${genderLabel}  年龄：${ageLabel}`);
  lines.push(`称谓：${relation ?? '未填写'}`);

  const grouped = new Map<number, string[]>();
  for (const item of healthItems) {
    const formatted = formatHealthItem(item);
    const list = grouped.get(item.type) ?? [];
    list.push(formatted);
    grouped.set(item.type, list);
  }
  for (const type of [1, 2, 3, 4, 5, 6]) {
    const label = HEALTH_TYPE_LABELS[type];
    const items = grouped.get(type);
    lines.push(`${label}：${items && items.length > 0 ? items.join('；') : '无'}`);
  }

  const abnormal: string[] = [];
  for (const record of records) {
    for (const item of record.items) {
      if (item.flag === 1 || item.flag === 2 || item.flag === 3) {
        const value = formatRecordItemValue(item);
        const arrow =
          item.flag === 1 ? ' ↑' : item.flag === 2 ? ' ↓' : ' 异常';
        abnormal.push(
          `${formatDateOnly(record.occurredAt)} ${item.name} ${value}${arrow}`
            .replace(/\s+/g, ' ')
            .trim(),
        );
      }
    }
  }
  lines.push(
    `近期异常指标（近 3 个月）：${
      abnormal.length > 0 ? limitJoined(abnormal, 220) : '无'
    }`,
  );

  // 近 3 个月最新指标（含正常值）：按指标名去重保留最新一次，常见慢病指标优先，
  // 保证用户问“我最近血糖怎么样”时即使血糖正常也能引用具体数字。
  lines.push(
    `近期指标（近 3 个月）：${
      formatRecentMetrics(records) ?? '无'
    }`,
  );

  // 近期就诊记录：带科室/医生/诊断，供回答引用就诊背景。
  const visits = records
    .filter((record) => record.type === 2)
    .map((record) => {
      const parts = [
        `${formatDateOnly(record.occurredAt)} ${record.title ?? '就诊'}`,
      ];
      if (record.facility) parts.push(` · ${record.facility}`);
      if (record.department) parts.push(` ${record.department}`);
      if (record.doctor) parts.push(` ${record.doctor}`);
      const diagnosis = record.diagnosis
        ?.replace(/\s+/g, ' ')
        .trim();
      if (diagnosis) {
        parts.push(`，诊断：${diagnosis.slice(0, 40)}`);
      }
      return parts.join('').trim();
    });
  lines.push(
    `近期就诊记录（近 3 个月）：${
      visits.length > 0 ? limitJoined(visits, 200) : '无'
    }`,
  );

  const recentRecords = records.map((record) => {
    const title =
      record.title ?? RECORD_TYPE_LABELS[record.type] ?? '健康记录';
    return `${formatDateOnly(record.occurredAt)} ${title}${
      record.facility ? ` · ${record.facility}` : ''
    }`;
  });
  lines.push(
    `近期记录（近 3 个月）：${
      recentRecords.length > 0 ? limitJoined(recentRecords, 160) : '无'
    }`,
  );

  return lines.join('\n');
}

const KEY_METRIC_KEYWORDS = [
  '血糖',
  '血压',
  '血脂',
  '胆固醇',
  '甘油三酯',
  '糖化',
  '尿酸',
  '肌酐',
  '转氨酶',
  '白细胞',
  '血红蛋白',
  '血小板',
  '心率',
  '体重',
];

function formatRecentMetrics(records: RecordLike[]): string | null {
  const seen = new Set<string>();
  const entries: Array<{ text: string; priority: number }> = [];
  for (const record of records) {
    for (const item of record.items) {
      const name = item.name?.trim();
      if (!name || seen.has(name)) continue;
      seen.add(name);
      if (item.flag === 1 || item.flag === 2 || item.flag === 3) continue;
      const value = formatRecordItemValue(item).replace(/\s+/g, ' ').trim();
      if (!value) continue;
      const priority = KEY_METRIC_KEYWORDS.some((keyword) =>
        name.includes(keyword),
      )
        ? 0
        : 1;
      entries.push({
        text: `${formatDateOnly(record.occurredAt)} ${name} ${value}`,
        priority,
      });
    }
  }
  if (entries.length === 0) return null;
  entries.sort((a, b) => a.priority - b.priority);
  return limitJoined(
    entries.map((entry) => entry.text),
    260,
  );
}

/** 拼接条目并限制总长度，超长时末尾加“等” */
function limitJoined(entries: string[], maxChars: number): string {
  const result: string[] = [];
  let length = 0;
  for (let index = 0; index < entries.length; index += 1) {
    const entry = entries[index];
    const extra = (result.length > 0 ? 1 : 0) + entry.length;
    if (result.length > 0 && length + extra > maxChars) {
      return `${result.join('；')}等`;
    }
    result.push(entry);
    length += extra;
  }
  return result.join('；');
}

function formatHealthItem(item: HealthItemLike): string {
  const parts: string[] = [];
  if (
    item.detail &&
    typeof item.detail === 'object' &&
    !Array.isArray(item.detail)
  ) {
    const detail = item.detail as Record<string, unknown>;
    for (const [key, label] of DETAIL_FIELDS) {
      const value = detail[key];
      if (typeof value === 'string' && value.trim().length > 0) {
        parts.push(`${label}：${value.trim()}`);
      }
    }
  }
  if (item.notedAt) parts.push(`日期：${formatDateOnly(item.notedAt)}`);
  return parts.length > 0
    ? `${item.name}（${parts.join('，')}）`
    : item.name;
}

function formatRecordItemValue(item: RecordItemLike): string {
  if (item.valueNum != null) {
    let num = '';
    if (typeof item.valueNum === 'number' || typeof item.valueNum === 'string') {
      num = String(item.valueNum);
    } else if (
      typeof item.valueNum === 'object' &&
      typeof (item.valueNum as { toString?: unknown }).toString === 'function'
    ) {
      num = (item.valueNum as { toString(): string }).toString();
    }
    return `${num}${item.unit ? ` ${item.unit}` : ''}`;
  }
  return item.valueText ?? '';
}

function truncateSummary(summary: string): string {
  if (summary.length <= MAX_PROFILE_SUMMARY_CHARS) return summary;
  return `${summary.slice(0, MAX_PROFILE_SUMMARY_CHARS - 1)}…`;
}
