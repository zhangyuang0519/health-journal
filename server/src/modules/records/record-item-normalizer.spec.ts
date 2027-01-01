import { parseDateOnly } from '../members/member-date.js';
import {
  computeFlag,
  normalizeRecordItem,
  resolveRefRule,
  round4,
  type NormalizerMetric,
} from './record-item-normalizer.js';

const NOW = new Date('2026-06-01T00:00:00.000Z');

const HGB: NormalizerMetric = {
  id: 1n,
  code: 'HGB',
  name: '血红蛋白',
  category: '血常规',
  defaultUnit: 'g/L',
  conversions: { 'g/L': 1, 'g/dL': 10 },
  refRules: [
    { sex: 'male', ageMin: 18, ageMax: 150, min: 130, max: 175, text: '130–175' },
    { sex: 'female', ageMin: 18, ageMax: 150, min: 115, max: 150, text: '115–150' },
  ],
};

const FEMALE = { gender: 2, birthDate: parseDateOnly('1985-01-01') };
const MALE = { gender: 1, birthDate: parseDateOnly('1985-01-01') };

describe('resolveRefRule', () => {
  it('按性别选择规则', () => {
    const female = resolveRefRule(
      HGB.refRules as never,
      FEMALE,
      NOW,
    );
    expect(female?.min).toBe(115);
    expect(female?.max).toBe(150);

    const male = resolveRefRule(HGB.refRules as never, MALE, NOW);
    expect(male?.min).toBe(130);
  });

  it('年龄不在区间返回 null；性别未知只匹配 all 规则', () => {
    const child = { gender: 2, birthDate: parseDateOnly('2020-01-01') };
    expect(resolveRefRule(HGB.refRules as never, child, NOW)).toBeNull();

    const rules = [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 1, max: 2, text: '1–2' },
      { sex: 'female', ageMin: 18, ageMax: 150, min: 3, max: 4, text: '3–4' },
    ];
    expect(resolveRefRule(rules, FEMALE, NOW)?.min).toBe(3);
    expect(
      resolveRefRule(rules, { gender: 0, birthDate: null }, NOW)?.min,
    ).toBe(1);
  });

  it('性别未知且只有性别特异规则时返回 null', () => {
    expect(
      resolveRefRule(HGB.refRules as never, { gender: 0, birthDate: null }, NOW),
    ).toBeNull();
  });
});

describe('computeFlag', () => {
  it('偏高 / 偏低 / 正常 / 无法判定', () => {
    expect(computeFlag(151, 115, 150)).toBe(1);
    expect(computeFlag(114.9, 115, 150)).toBe(2);
    expect(computeFlag(130, 115, 150)).toBe(0);
    expect(computeFlag(130, null, null)).toBeNull();
    expect(computeFlag(null, 115, 150)).toBeNull();
    expect(computeFlag(5, null, 10)).toBe(0);
    expect(computeFlag(11, null, 10)).toBe(1);
    expect(computeFlag(4.9, 5, null)).toBe(2);
  });
});

describe('normalizeRecordItem', () => {
  it('使用词典名称/分类/默认单位，并按成员匹配参考范围与 flag', () => {
    const item = normalizeRecordItem(
      { metricId: '1', valueNum: 100 },
      HGB,
      FEMALE,
      NOW,
    );
    expect(item).toEqual({
      metricId: 1n,
      rawName: '血红蛋白',
      name: '血红蛋白',
      category: '血常规',
      valueNum: 100,
      valueText: null,
      unit: 'g/L',
      refMin: 115,
      refMax: 150,
      refText: '115–150',
      flag: 2,
    });
  });

  it('报告印刷的参考范围优先，不被词典默认值覆盖', () => {
    const item = normalizeRecordItem(
      {
        name: '血红蛋白',
        valueNum: 100,
        unit: 'g/L',
        refMin: 90,
        refMax: 110,
        refText: '90-110',
      },
      HGB,
      FEMALE,
      NOW,
    );
    expect(item.refMin).toBe(90);
    expect(item.refMax).toBe(110);
    expect(item.refText).toBe('90-110');
    expect(item.flag).toBe(0);
  });

  it('单位可换算时换算到默认单位再比对（g/dL → g/L）', () => {
    const item = normalizeRecordItem(
      { metricId: '1', valueNum: 10, unit: 'g/dL' },
      HGB,
      FEMALE,
      NOW,
    );
    expect(item.valueNum).toBe(100);
    expect(item.unit).toBe('g/L');
    expect(item.refMin).toBe(115);
    expect(item.refMax).toBe(150);
    expect(item.flag).toBe(2);
  });

  it('单位无法换算时不套用默认单位参考范围', () => {
    const item = normalizeRecordItem(
      { name: '血红蛋白', valueNum: 100, unit: '未知单位' },
      HGB,
      FEMALE,
      NOW,
    );
    expect(item.valueNum).toBe(100);
    expect(item.unit).toBe('未知单位');
    expect(item.refMin).toBeNull();
    expect(item.refMax).toBeNull();
    expect(item.refText).toBeNull();
    expect(item.flag).toBeNull();
  });

  it('非数值结果不臆测 flag，但带出规则说明文本', () => {
    const metric: NormalizerMetric = {
      id: 2n,
      code: 'U-PRO',
      name: '尿蛋白',
      category: '尿常规',
      defaultUnit: null,
      conversions: {},
      refRules: [{ sex: 'all', ageMin: 0, ageMax: 150, text: '阴性' }],
    };
    const item = normalizeRecordItem(
      { metricId: '2', valueText: '阴性' },
      metric,
      FEMALE,
      NOW,
    );
    expect(item.valueNum).toBeNull();
    expect(item.valueText).toBe('阴性');
    expect(item.refMin).toBeNull();
    expect(item.refMax).toBeNull();
    expect(item.refText).toBe('阴性');
    expect(item.flag).toBeNull();
  });

  it('自定义指标（无词典）只做基础标准化', () => {
    const item = normalizeRecordItem(
      { name: '某新型指标', valueNum: 3.14159, rawName: '某新型指标（原文）' },
      null,
      FEMALE,
      NOW,
    );
    expect(item.metricId).toBeNull();
    expect(item.name).toBe('某新型指标');
    expect(item.rawName).toBe('某新型指标（原文）');
    expect(item.valueNum).toBe(3.1416);
    expect(item.flag).toBeNull();
  });

  it('缺少名称或数值时抛 400', () => {
    expect(() =>
      normalizeRecordItem({ valueNum: 1 }, null, FEMALE, NOW),
    ).toThrow(/指标项需填写名称/);
    expect(() =>
      normalizeRecordItem({ name: 'X' }, null, FEMALE, NOW),
    ).toThrow(/请填写「X」的数值或结果/);
  });

  it('round4 保留 4 位小数', () => {
    expect(round4(0.1 + 0.2)).toBe(0.3);
    expect(round4(1.23456)).toBe(1.2346);
  });
});
