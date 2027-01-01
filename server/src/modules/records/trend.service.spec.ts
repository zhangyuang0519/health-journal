import { BadRequestException, NotFoundException } from '@nestjs/common';
import { parseDateOnly } from '../members/member-date.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { TrendService } from './trend.service.js';

const NOW = new Date('2026-06-01T01:00:00.000Z');
const BIRTH = parseDateOnly('1985-01-01');
const MEMBER = { id: 1n, gender: 1, birthDate: BIRTH };

const GLU_METRIC = {
  id: 6n,
  code: 'GLU',
  name: '空腹血糖',
  aliases: ['血糖', '葡萄糖'],
  category: '血糖',
  defaultUnit: 'mmol/L',
  conversions: { 'mmol/L': 1, 'mg/dL': 0.0555 },
  isTrendable: true,
  refRules: [
    {
      sex: 'all',
      ageMin: 18,
      ageMax: 150,
      min: 3.9,
      max: 6.1,
      text: '3.9–6.1',
    },
  ],
  createdAt: NOW,
  updatedAt: NOW,
};

const HGB_METRIC = {
  id: 1n,
  code: 'HGB',
  name: '血红蛋白',
  aliases: ['血红蛋白'],
  category: '血常规',
  defaultUnit: 'g/L',
  conversions: { 'g/L': 1, 'g/dL': 10 },
  isTrendable: true,
  refRules: [
    { sex: 'male', ageMin: 18, ageMax: 150, min: 130, max: 175, text: '130–175' },
  ],
  createdAt: NOW,
  updatedAt: NOW,
};

const URINE_PROTEIN_METRIC = {
  ...GLU_METRIC,
  id: 9n,
  code: 'U-PRO',
  name: '尿蛋白',
  defaultUnit: null,
  conversions: {},
  isTrendable: false,
};

function makeItem(overrides: Record<string, unknown> = {}) {
  const occurredAt = (overrides.occurredAt as Date | undefined) ?? NOW;
  const recordOverride = overrides.record as
    | {
        id: bigint;
        type: number;
        title: string | null;
        occurredAt: Date;
      }
    | undefined;
  const { record: _record, ...rest } = overrides;
  return {
    id: 11n,
    recordId: 9n,
    metricId: 6n,
    rawName: null,
    name: '空腹血糖',
    category: '血糖',
    valueNum: 5.2,
    valueText: null,
    unit: 'mmol/L',
    refMin: 3.9,
    refMax: 6.1,
    refText: '3.9-6.1',
    flag: 0,
    confidence: null,
    createdAt: NOW,
    updatedAt: NOW,
    ...rest,
    record: recordOverride ?? {
      id: (overrides.recordId as bigint | undefined) ?? 9n,
      type: 1,
      title: '体检',
      occurredAt,
    },
  };
}

function makePrisma() {
  const prisma = {
    metric: { findUnique: vi.fn() },
    recordItem: { findMany: vi.fn() },
  };
  return prisma;
}

function makeService(prisma = makePrisma()) {
  return {
    prisma,
    service: new TrendService(prisma as unknown as PrismaService),
  };
}

describe('TrendService.getSeries', () => {
  it('按时间升序返回点，并把不同单位换算到默认单位（含参考范围）', async () => {
    const { service, prisma } = makeService();
    prisma.metric.findUnique.mockResolvedValue(GLU_METRIC);
    prisma.recordItem.findMany.mockResolvedValue([
      makeItem({
        id: 12n,
        recordId: 10n,
        valueNum: 100,
        unit: 'mg/dL',
        refMin: 70,
        refMax: 100,
        refText: '70-100 mg/dL',
        occurredAt: new Date('2026-06-01T00:00:00.000Z'),
        record: {
          id: 10n,
          type: 2,
          title: '复查',
          occurredAt: new Date('2026-06-01T00:00:00.000Z'),
        },
      }),
      makeItem({
        id: 11n,
        valueNum: 5.2,
        unit: 'mmol/L',
        occurredAt: new Date('2026-05-01T00:00:00.000Z'),
      }),
    ]);

    const series = await service.getSeries(MEMBER, 'GLU');

    expect(series.metric.code).toBe('GLU');
    expect(series.unit).toBe('mmol/L');
    expect(series.skippedPoints).toBe(0);
    expect(series.points).toHaveLength(2);
    expect(series.points[0]).toMatchObject({
      recordId: '9',
      occurredAt: '2026-05-01T00:00:00.000Z',
      valueNum: 5.2,
      unit: 'mmol/L',
      sourceUnit: 'mmol/L',
      converted: false,
    });
    expect(series.points[1]).toMatchObject({
      recordId: '10',
      recordType: 2,
      recordTitle: '复查',
      occurredAt: '2026-06-01T00:00:00.000Z',
      valueNum: 5.55,
      unit: 'mmol/L',
      sourceUnit: 'mg/dL',
      converted: true,
      refMin: 3.885,
      refMax: 5.55,
      refText: '3.885–5.55',
      flag: 0,
    });
    // 参考区间带优先取最近一条带印刷范围的点
    expect(series.reference).toEqual({
      min: 3.885,
      max: 5.55,
      text: '3.885–5.55',
      source: 'record',
    });
  });

  it('所有点都没有印刷范围时回退词典默认范围（按成员性别年龄）', async () => {
    const { service, prisma } = makeService();
    prisma.metric.findUnique.mockResolvedValue(HGB_METRIC);
    prisma.recordItem.findMany.mockResolvedValue([
      makeItem({
        metricId: 1n,
        valueNum: 120,
        unit: 'g/L',
        refMin: null,
        refMax: null,
        refText: null,
        flag: null,
      }),
    ]);

    const series = await service.getSeries(MEMBER, 'HGB');

    expect(series.reference).toEqual({
      min: 130,
      max: 175,
      text: '130–175',
      source: 'metric_default',
    });
    // 条目未保存印刷范围时点本身不带参考范围（参考带由 response.reference 提供）
    expect(series.points[0].refMin).toBeNull();
    expect(series.points[0].refMax).toBeNull();
    expect(series.points[0].flag).toBeNull();
    expect(series.points[0].refText).toBeNull();
  });

  it('无法换算到统一单位的点被跳过并计数', async () => {
    const { service, prisma } = makeService();
    prisma.metric.findUnique.mockResolvedValue(GLU_METRIC);
    prisma.recordItem.findMany.mockResolvedValue([
      makeItem({
        id: 11n,
        occurredAt: new Date('2026-05-01T00:00:00.000Z'),
        valueNum: 5.2,
        unit: 'mmol/L',
      }),
      makeItem({
        id: 12n,
        occurredAt: new Date('2026-05-10T00:00:00.000Z'),
        valueNum: 90,
        unit: 'unknown-unit',
        refMin: null,
        refMax: null,
        refText: null,
      }),
      makeItem({
        id: 13n,
        occurredAt: new Date('2026-06-01T00:00:00.000Z'),
        valueNum: 5.8,
        unit: 'mmol/L',
      }),
    ]);

    const series = await service.getSeries(MEMBER, 'GLU');

    expect(series.points.map((p) => p.valueNum)).toEqual([5.2, 5.8]);
    expect(series.skippedPoints).toBe(1);
  });

  it('指标不存在返回 404 METRIC_NOT_FOUND，不支持趋势返回 400 METRIC_NOT_TRENDABLE', async () => {
    const { service, prisma } = makeService();
    prisma.metric.findUnique.mockResolvedValue(null);
    await expect(service.getSeries(MEMBER, 'NOPE')).rejects.toMatchObject({
      status: 404,
      response: { code: 'METRIC_NOT_FOUND' },
    });
    await expect(service.getSeries(MEMBER, 'NOPE')).rejects.toBeInstanceOf(
      NotFoundException,
    );

    prisma.metric.findUnique.mockResolvedValue(URINE_PROTEIN_METRIC);
    await expect(service.getSeries(MEMBER, 'U-PRO')).rejects.toMatchObject({
      status: 400,
      response: { code: 'METRIC_NOT_TRENDABLE' },
    });
    await expect(service.getSeries(MEMBER, 'U-PRO')).rejects.toBeInstanceOf(
      BadRequestException,
    );
  });
});

describe('TrendService.listMetrics', () => {
  it('按指标分组只返回可画趋势且有数值数据的指标，按最近时间倒序并统一单位', async () => {
    const { service, prisma } = makeService();
    prisma.recordItem.findMany.mockResolvedValue([
      {
        ...makeItem({
          id: 11n,
          metricId: 6n,
          valueNum: 5.2,
          unit: 'mmol/L',
          occurredAt: new Date('2026-05-01T00:00:00.000Z'),
        }),
        metric: GLU_METRIC,
      },
      {
        ...makeItem({
          id: 12n,
          metricId: 6n,
          valueNum: 100,
          unit: 'mg/dL',
          occurredAt: new Date('2026-06-01T00:00:00.000Z'),
        }),
        metric: GLU_METRIC,
      },
      {
        ...makeItem({
          id: 13n,
          metricId: 1n,
          name: '血红蛋白',
          valueNum: 120,
          unit: 'g/L',
          occurredAt: new Date('2026-05-20T00:00:00.000Z'),
          record: {
            id: 20n,
            type: 1,
            title: null,
            occurredAt: new Date('2026-05-20T00:00:00.000Z'),
          },
        }),
        metric: HGB_METRIC,
      },
      {
        ...makeItem({ id: 14n, metricId: 9n, valueNum: 1, unit: null }),
        metric: URINE_PROTEIN_METRIC,
      },
      { ...makeItem({ id: 15n, metricId: null, valueNum: 3 }), metric: null },
    ]);

    const list = await service.listMetrics(1n);

    expect(list).toHaveLength(2);
    expect(list[0]).toMatchObject({
      code: 'GLU',
      name: '空腹血糖',
      unit: 'mmol/L',
      pointCount: 2,
      latestValue: 5.55,
      latestFlag: 0,
      latestAt: '2026-06-01T00:00:00.000Z',
    });
    expect(list[1]).toMatchObject({
      code: 'HGB',
      unit: 'g/L',
      pointCount: 1,
      latestValue: 120,
    });
    expect(prisma.recordItem.findMany).toHaveBeenCalledWith(
      expect.objectContaining({
        where: {
          metricId: { not: null },
          valueNum: { not: null },
          record: { memberId: 1n, deletedAt: null },
        },
      }),
    );
  });
});
