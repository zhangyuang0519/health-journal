import { loadMetricsSeed, validateMetricsSeed } from './metrics-seed.js';

describe('指标词典种子数据', () => {
  const metrics = loadMetricsSeed();

  it('校验通过且条数在 150~200 之间', () => {
    expect(metrics.length).toBeGreaterThanOrEqual(150);
    expect(metrics.length).toBeLessThanOrEqual(200);
    expect(validateMetricsSeed(metrics)).toEqual([]);
  });

  it('覆盖常见检验分类，且每个指标的编码/名称非空', () => {
    const categories = new Set(metrics.map((m) => m.category));
    for (const required of ['血常规', '尿常规', '肝功能', '肾功能', '血脂', '血糖', '电解质']) {
      expect(categories.has(required)).toBe(true);
    }
    for (const m of metrics) {
      expect(m.code.length).toBeGreaterThan(0);
      expect(m.name.length).toBeGreaterThan(0);
      expect(m.aliases.length).toBeGreaterThan(0);
    }
  });

  it('关键指标包含常见别名与单位换算（如 ALT、GLU、CREA）', () => {
    const byCode = new Map(metrics.map((m) => [m.code, m]));
    expect(byCode.get('ALT')?.aliases).toContain('谷丙转氨酶');
    expect(byCode.get('GLU')?.defaultUnit).toBe('mmol/L');
    expect(byCode.get('GLU')?.conversions['mg/dL']).toBeCloseTo(0.0555);
    expect(byCode.get('CREA')?.conversions['mg/dL']).toBeCloseTo(88.4);
    expect(byCode.get('HGB')?.conversions['g/dL']).toBe(10);
  });

  it('能检出重复编码、非法参考区间与禁用词', () => {
    const sample = [
      {
        ...metrics[0],
        refRules: [{ sex: 'all', ageMin: 0, ageMax: 10, min: 5, max: 1, text: 'x' }],
      },
    ];
    const errors = validateMetricsSeed(sample);
    expect(errors.some((e) => e.includes('150~200'))).toBe(true);
    expect(errors.some((e) => e.includes('min > max'))).toBe(true);

    const banned = [{ ...metrics[0], name: '问诊测试' }];
    expect(validateMetricsSeed(banned).some((e) => e.includes('禁用词'))).toBe(true);
  });
});
