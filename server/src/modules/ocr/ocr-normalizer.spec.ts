import { parseDateOnly } from '../members/member-date.js';
import type { NormalizerMetric } from '../records/record-item-normalizer.js';
import { buildFakeOcrRawResult } from './ocr-fake-recognizer.js';
import { matchMetricForOcr, normalizeOcrResult } from './ocr-normalizer.js';

const NOW = new Date('2026-06-01T00:00:00.000Z');
const FEMALE = { gender: 2, birthDate: parseDateOnly('1985-01-01') };

const METRICS: NormalizerMetric[] = [
  {
    id: 1n,
    code: 'HGB',
    name: '血红蛋白',
    aliases: ['血红蛋白浓度', '血色素', 'Hb', 'HGB'],
    category: '血常规',
    defaultUnit: 'g/L',
    conversions: { 'g/L': 1, 'g/dL': 10 },
    refRules: [
      {
        sex: 'female',
        ageMin: 18,
        ageMax: 150,
        min: 115,
        max: 150,
        text: '115–150',
      },
    ],
  },
  {
    id: 2n,
    code: 'WBC',
    name: '白细胞计数',
    aliases: ['白细胞', '白细胞数', 'WBC'],
    category: '血常规',
    defaultUnit: '10^9/L',
    conversions: {},
    refRules: [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 3.5, max: 9.5, text: '3.5–9.5' },
    ],
  },
  {
    id: 3n,
    code: 'PLT',
    name: '血小板计数',
    aliases: ['血小板', 'PLT'],
    category: '血常规',
    defaultUnit: '10^9/L',
    conversions: {},
    refRules: [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 125, max: 350, text: '125–350' },
    ],
  },
];

describe('matchMetricForOcr', () => {
  it('编码/名称/别名精确匹配（忽略大小写）', () => {
    expect(matchMetricForOcr('hgb', METRICS)?.id).toBe(1n);
    expect(matchMetricForOcr('血红蛋白', METRICS)?.id).toBe(1n);
    expect(matchMetricForOcr('白细胞', METRICS)?.id).toBe(2n);
  });

  it('包含模糊匹配取最长命中', () => {
    expect(matchMetricForOcr('血红蛋白测定', METRICS)?.id).toBe(1n);
    expect(matchMetricForOcr('血常规-白细胞', METRICS)?.id).toBe(2n);
  });

  it('匹配不到返回 null', () => {
    expect(matchMetricForOcr('某新型指标', METRICS)).toBeNull();
    expect(matchMetricForOcr('  ', METRICS)).toBeNull();
  });
});

describe('normalizeOcrResult', () => {
  it('体检报告假结果：匹配词典、按成员参考范围标记 ↑↓ 并保留置信度', () => {
    const result = normalizeOcrResult(
      1,
      buildFakeOcrRawResult(1),
      FEMALE,
      METRICS,
      NOW,
    );
    expect(result.recordType).toBe(1);
    expect(result.title).toBe('体检报告（示例）');
    expect(result.occurredAt).toBe('2026-06-01');
    expect(result.facility).toBe('示例医院');
    expect(result.items).toHaveLength(3);
    expect(result.items[0]).toMatchObject({
      metricId: '1',
      rawName: '血红蛋白',
      name: '血红蛋白',
      category: '血常规',
      valueNum: 100,
      unit: 'g/L',
      refMin: 115,
      refMax: 150,
      refText: '115–150',
      flag: 2,
      confidence: 0.92,
    });
    expect(result.items[1]).toMatchObject({
      metricId: '2',
      name: '白细胞计数',
      rawName: '白细胞',
      valueNum: 5.2,
      flag: 0,
      confidence: 0.62,
    });
    expect(result.items[2]).toMatchObject({
      metricId: '3',
      name: '血小板计数',
      flag: 0,
      confidence: 0.88,
    });
  });

  it('印刷参考范围优先、单位可换算、置信度归一化与无效条目跳过', () => {
    const result = normalizeOcrResult(
      1,
      {
        occurredAt: '2026-02-30',
        items: [
          {
            rawName: '血红蛋白',
            valueNum: 10,
            unit: 'g/dL',
            confidence: 1.5,
          },
          {
            rawName: '血红蛋白',
            valueNum: 100,
            unit: 'g/L',
            refMin: 90,
            refMax: 110,
            refText: '90-110',
            confidence: -0.2,
          },
          { rawName: '血红蛋白', valueNum: 100 },
          { rawName: '无值项' },
          { rawName: '', valueNum: 1 },
          { rawName: '自定义项', valueText: '阴性' },
        ],
      },
      FEMALE,
      METRICS,
      NOW,
    );
    expect(result.occurredAt).toBeNull();
    expect(result.items).toHaveLength(4);
    // 10 g/dL → 100 g/L，按女性规则偏低
    expect(result.items[0]).toMatchObject({
      valueNum: 100,
      unit: 'g/L',
      refMin: 115,
      refMax: 150,
      flag: 2,
      confidence: 1,
    });
    // 印刷范围优先
    expect(result.items[1]).toMatchObject({
      refMin: 90,
      refMax: 110,
      refText: '90-110',
      flag: 0,
      confidence: 0,
    });
    // 自定义指标不臆测 flag，缺省置信度 0.5
    expect(result.items[3]).toMatchObject({
      metricId: null,
      name: '自定义项',
      valueText: '阴性',
      flag: null,
      confidence: 0.5,
    });
  });

  it('就诊记录假结果：字段清洗、extra 清洗与字段置信度', () => {
    const result = normalizeOcrResult(
      2,
      buildFakeOcrRawResult(2),
      FEMALE,
      METRICS,
      NOW,
    );
    expect(result).toMatchObject({
      recordType: 2,
      title: '就诊记录（示例）',
      occurredAt: '2026-06-01',
      facility: '示例医院',
      department: '内科',
      doctor: '张医生',
      diagnosis: '上呼吸道感染，多休息多喝水',
      notes: '遵医嘱按时服药，不适随诊',
      extra: { prescription: '示例药物', fee: '128' },
    });
    expect(result.items).toEqual([]);
    expect(result.fieldConfidence.doctor).toBeCloseTo(0.66);
    expect(result.fieldConfidence['extra.prescription']).toBeCloseTo(0.72);
  });

  it('extra 非对象/非法类型被清洗，数字转字符串', () => {
    const result = normalizeOcrResult(
      2,
      { extra: { a: '  ', b: 1, c: null, d: true } },
      FEMALE,
      METRICS,
      NOW,
    );
    expect(result.extra).toEqual({ b: '1', d: 'true' });
  });
});
