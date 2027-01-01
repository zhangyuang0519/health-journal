import type { PrismaService } from '../prisma/prisma.service.js';
import {
  MetricsService,
  parseAliases,
  parseConversions,
  parseRefRules,
} from './metrics.service.js';

function makeMetric(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    code: 'GLU',
    name: '空腹血糖',
    aliases: ['血糖', '葡萄糖', 'GLU'],
    category: '血糖',
    defaultUnit: 'mmol/L',
    conversions: { 'mmol/L': 1, 'mg/dL': 0.0555 },
    isTrendable: true,
    refRules: [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 3.9, max: 6.1, text: '3.9–6.1' },
    ],
    createdAt: new Date(),
    updatedAt: new Date(),
    ...overrides,
  };
}

function makeService(rows: unknown[] = []) {
  const prisma = {
    metric: { findMany: vi.fn().mockResolvedValue(rows) },
  };
  const service = new MetricsService(prisma as unknown as PrismaService);
  return { prisma, service };
}

describe('MetricsService', () => {
  it('q 为空返回按 id 排序的前 limit 条', async () => {
    const { prisma, service } = makeService([
      makeMetric(),
      makeMetric({ id: 2n, code: 'WBC', name: '白细胞' }),
    ]);
    const result = await service.search(undefined, 1);
    expect(prisma.metric.findMany).toHaveBeenCalledWith({
      orderBy: { id: 'asc' },
    });
    expect(result).toHaveLength(1);
    expect(result[0]?.code).toBe('GLU');
    expect(result[0]?.id).toBe('1');
  });

  it('按名称/别名/编码匹配，不区分大小写，精确命中排最前', async () => {
    const { service } = makeService([
      makeMetric({ id: 1n, code: 'GLU', name: '空腹血糖', aliases: ['血糖'] }),
      makeMetric({
        id: 2n,
        code: 'HBA1C',
        name: '糖化血红蛋白',
        aliases: ['血糖化', 'HbA1c'],
      }),
      makeMetric({ id: 3n, code: 'X', name: '无关指标', aliases: [] }),
    ]);

    const byAlias = await service.search('血糖');
    expect(byAlias.map((m) => m.code)).toEqual(['GLU', 'HBA1C']);

    const byCode = await service.search('hba1c');
    expect(byCode.map((m) => m.code)).toEqual(['HBA1C']);

    const exact = await service.search('糖化血红蛋白');
    expect(exact.map((m) => m.code)).toEqual(['HBA1C']);
  });

  it('limit 被限制在 1~50', async () => {
    const rows = Array.from({ length: 60 }, (_, i) =>
      makeMetric({ id: BigInt(i + 1), code: `M${i}`, name: `指标${i}`, aliases: [] }),
    );
    const { service } = makeService(rows);
    expect((await service.search('', 999)).length).toBe(50);
    expect((await service.search('', 0)).length).toBe(1);
  });

  it('toPublicMetric 输出字符串 id 与合法 JSON 字段', async () => {
    const { service } = makeService([
      makeMetric({
        aliases: ['血糖', 123],
        conversions: { 'mmol/L': 1, bad: -1 },
        refRules: [
          { sex: 'all', ageMin: 18, ageMax: 150, min: 3.9, text: '3.9–6.1' },
          { sex: 'all', missing: true },
        ],
      }),
    ]);
    const [metric] = await service.search('血糖');
    expect(metric).toEqual({
      id: '1',
      code: 'GLU',
      name: '空腹血糖',
      aliases: ['血糖'],
      category: '血糖',
      defaultUnit: 'mmol/L',
      conversions: { 'mmol/L': 1 },
      isTrendable: true,
      refRules: [
        { sex: 'all', ageMin: 18, ageMax: 150, min: 3.9, text: '3.9–6.1' },
      ],
    });
  });
});

describe('指标词典 JSON 解析', () => {
  it('parseAliases / parseConversions / parseRefRules 容错', () => {
    expect(parseAliases(null)).toEqual([]);
    expect(parseAliases(['a', 1, '', 'b'])).toEqual(['a', '', 'b']);
    expect(parseConversions({ a: 1, b: 'x', c: 0 })).toEqual({ a: 1 });
    expect(parseRefRules('bad')).toEqual([]);
  });
});
