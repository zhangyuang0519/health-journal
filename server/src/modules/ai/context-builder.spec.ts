import { NotFoundException } from '@nestjs/common';
import {
  invalidateMemberContext,
  memberContextCacheKey,
  MEMBER_CONTEXT_CACHE_TTL_SECONDS,
} from '../../common/utils/member-context-cache.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { RedisService } from '../redis/redis.service.js';
import {
  ContextBuilder,
  MAX_PROFILE_SUMMARY_CHARS,
} from './context-builder.js';

function makePrisma() {
  return {
    member: { findFirst: vi.fn() },
    memberHealthItem: { findMany: vi.fn() },
    record: { findMany: vi.fn() },
  };
}

function makeRedis() {
  const store = new Map<string, string>();
  const client = {
    get: vi.fn(async (key: string) => store.get(key) ?? null),
    set: vi.fn(async (key: string, value: string) => {
      store.set(key, value);
      return 'OK';
    }),
    del: vi.fn(async (key: string) => {
      store.delete(key);
      return 1;
    }),
  };
  return { store, service: { client } };
}

function makeMember(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    familyId: 10n,
    name: '王奶奶',
    gender: 2,
    birthDate: new Date('1950-01-01T00:00:00.000Z'),
    relation: '奶奶',
    deletedAt: null,
    ...overrides,
  };
}

function makeHealthItem(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    memberId: 1n,
    type: 1,
    name: '青霉素',
    detail: { reaction: '皮疹' },
    status: 1,
    notedAt: null,
    ...overrides,
  };
}

function makeRecord(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    memberId: 1n,
    type: 4,
    title: '日常测量',
    facility: '社区医院',
    occurredAt: new Date('2026-12-20T00:00:00.000Z'),
    items: [],
    ...overrides,
  };
}

describe('ContextBuilder', () => {
  it('构建成员档案摘要：基本信息、六类健康档案项、近期异常指标与近期记录', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.memberHealthItem.findMany.mockResolvedValue([
      makeHealthItem({ type: 1, name: '青霉素', detail: { reaction: '皮疹' } }),
      makeHealthItem({
        type: 2,
        name: '高血压',
        detail: { note: '10 年' },
        id: 2n,
      }),
      makeHealthItem({
        type: 3,
        name: '氨氯地平',
        detail: { dose: '5mg', frequency: '每日一次' },
        id: 3n,
      }),
    ]);
    prisma.record.findMany.mockResolvedValue([
      makeRecord({
        items: [
          {
            name: '空腹血糖',
            valueNum: 8.2,
            valueText: null,
            unit: 'mmol/L',
            flag: 1,
          },
          {
            name: '尿蛋白',
            valueNum: null,
            valueText: '阴性',
            unit: null,
            flag: null,
          },
        ],
      }),
    ]);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    const ctx = await builder.build(1n);

    expect(ctx.name).toBe('王奶奶');
    expect(ctx.ageGroup).toBe('elder');
    expect(ctx.summary).toContain('称呼：王奶奶  性别：女  年龄：');
    expect(ctx.summary).toContain('称谓：奶奶');
    expect(ctx.summary).toContain('过敏史：青霉素（反应：皮疹）');
    expect(ctx.summary).toContain('慢性病：高血压（备注：10 年）');
    expect(ctx.summary).toContain('长期用药：氨氯地平（剂量：5mg，频次：每日一次）');
    expect(ctx.summary).toContain('手术史：无');
    expect(ctx.summary).toContain(
      '近期异常指标（近 3 个月）：2026-12-20 空腹血糖 8.2 mmol/L ↑',
    );
    expect(ctx.summary).toContain(
      '近期记录（近 3 个月）：2026-12-20 日常测量 · 社区医院',
    );
    expect(redis.service.client.set).toHaveBeenCalledWith(
      memberContextCacheKey(1n),
      expect.any(String),
      'EX',
      MEMBER_CONTEXT_CACHE_TTL_SECONDS,
    );
  });

  it('近期指标包含正常值（去重取最新、常见指标优先），就诊记录带科室与诊断', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.memberHealthItem.findMany.mockResolvedValue([]);
    prisma.record.findMany.mockResolvedValue([
      makeRecord({
        id: 3n,
        type: 2,
        title: '社区复诊',
        facility: '社区卫生服务中心',
        department: '内科',
        doctor: '李医生',
        diagnosis: '上呼吸道感染，建议多休息\n三天后复诊',
        occurredAt: new Date('2026-12-25T00:00:00.000Z'),
        items: [],
      }),
      makeRecord({
        id: 2n,
        type: 1,
        title: '年度体检',
        facility: '体检中心',
        occurredAt: new Date('2026-12-20T00:00:00.000Z'),
        items: [
          {
            name: '尿蛋白',
            valueNum: null,
            valueText: '阴性',
            unit: null,
            flag: 0,
          },
          {
            name: '空腹血糖',
            valueNum: 5.4,
            valueText: null,
            unit: 'mmol/L',
            flag: 0,
          },
        ],
      }),
      makeRecord({
        id: 1n,
        type: 1,
        title: '旧体检',
        facility: '体检中心',
        occurredAt: new Date('2026-11-01T00:00:00.000Z'),
        items: [
          {
            name: '空腹血糖',
            valueNum: 6.1,
            valueText: null,
            unit: 'mmol/L',
            flag: 0,
          },
        ],
      }),
    ]);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    const ctx = await builder.build(1n);

    expect(ctx.summary).toContain(
      '近期指标（近 3 个月）：2026-12-20 空腹血糖 5.4 mmol/L',
    );
    expect(ctx.summary).not.toContain('2026-11-01 空腹血糖 6.1');
    expect(ctx.summary).toContain('2026-12-20 尿蛋白 阴性');
    // 常见慢病指标排在前面
    expect(ctx.summary.indexOf('空腹血糖 5.4')).toBeLessThan(
      ctx.summary.indexOf('尿蛋白 阴性'),
    );
    expect(ctx.summary).toContain(
      '近期就诊记录（近 3 个月）：2026-12-25 社区复诊 · 社区卫生服务中心 内科 李医生，诊断：上呼吸道感染，建议多休息 三天后复诊',
    );
    expect(ctx.summary.length).toBeLessThanOrEqual(MAX_PROFILE_SUMMARY_CHARS);
  });

  it('按年龄分组：儿童 <14、老人 >=60、其他成人', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    prisma.memberHealthItem.findMany.mockResolvedValue([]);
    prisma.record.findMany.mockResolvedValue([]);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: new Date('1990-01-01T00:00:00.000Z') }),
    );
    expect((await builder.build(1n)).ageGroup).toBe('adult');

    const childYear = new Date().getUTCFullYear() - 5;
    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: new Date(Date.UTC(childYear, 0, 1)) }),
    );
    expect((await builder.build(2n)).ageGroup).toBe('child');

    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: new Date('1950-01-01T00:00:00.000Z') }),
    );
    expect((await builder.build(3n)).ageGroup).toBe('elder');
  });

  it('命中 Redis 缓存时不查库；invalidate 后重新构建', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.memberHealthItem.findMany.mockResolvedValue([]);
    prisma.record.findMany.mockResolvedValue([]);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    const first = await builder.build(1n);
    expect(prisma.member.findFirst).toHaveBeenCalledTimes(1);
    expect(first.summary).toContain('称呼：王奶奶');

    prisma.member.findFirst.mockResolvedValue(makeMember({ name: '王阿姨' }));
    const second = await builder.build(1n);
    expect(second.summary).toBe(first.summary);
    expect(prisma.member.findFirst).toHaveBeenCalledTimes(1);

    await invalidateMemberContext(
      redis.service as unknown as RedisService,
      1n,
    );
    expect(redis.service.client.del).toHaveBeenCalledWith(
      memberContextCacheKey(1n),
    );

    const third = await builder.build(1n);
    expect(third.summary).toContain('称呼：王阿姨');
    expect(prisma.member.findFirst).toHaveBeenCalledTimes(2);
  });

  it('成员不存在或已删除时抛 404 MEMBER_NOT_FOUND', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    prisma.member.findFirst.mockResolvedValue(null);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    await expect(builder.build(99n)).rejects.toThrow(NotFoundException);
  });

  it('Redis 读写失败不影响构建；摘要超长会截断', async () => {
    const prisma = makePrisma();
    const redis = makeRedis();
    redis.service.client.get.mockRejectedValue(new Error('redis down'));
    redis.service.client.set.mockRejectedValue(new Error('redis down'));
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.memberHealthItem.findMany.mockResolvedValue(
      Array.from({ length: 80 }, (_, index) =>
        makeHealthItem({
          id: BigInt(index + 1),
          type: 2,
          name: `很长的慢性病名称${index}`,
          detail: { note: '长期随访备注信息' },
        }),
      ),
    );
    prisma.record.findMany.mockResolvedValue([]);
    const builder = new ContextBuilder(
      prisma as unknown as PrismaService,
      redis.service as unknown as RedisService,
    );

    const ctx = await builder.build(1n);

    expect(ctx.summary.length).toBeLessThanOrEqual(MAX_PROFILE_SUMMARY_CHARS);
    expect(ctx.summary.endsWith('…')).toBe(true);
  });
});
