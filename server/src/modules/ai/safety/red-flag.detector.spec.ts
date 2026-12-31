import { RedFlagDetector } from './red-flag.detector.js';
import { loadRedFlagRules } from './safety-config.js';

describe('RedFlagDetector', () => {
  const detector = new RedFlagDetector();

  it('规则配置加载 30~50 条，id 唯一、正则合法、分组完整', () => {
    const config = loadRedFlagRules();
    expect(config.rules.length).toBeGreaterThanOrEqual(30);
    expect(config.rules.length).toBeLessThanOrEqual(50);
    expect(new Set(config.rules.map((rule) => rule.id)).size).toBe(
      config.rules.length,
    );
    const groups = new Set(config.rules.map((rule) => rule.group));
    expect(groups).toEqual(new Set(['adult', 'child', 'mental']));
    for (const rule of config.rules) {
      expect(rule.patterns.length).toBeGreaterThan(0);
      for (const pattern of rule.patterns) {
        expect(() => new RegExp(pattern, 'i')).not.toThrow();
      }
    }
  });

  it('命中成人急症：胸口疼喘不上气、胸闷、卒中、大出血', () => {
    const chest = detector.detect('胸口疼喘不上气');
    expect(chest.hit).toBe(true);
    expect(chest.type).toBe('emergency');
    expect(chest.ruleIds).toEqual(
      expect.arrayContaining(['adult.chest_pain', 'adult.dyspnea']),
    );

    expect(detector.detect('最近总是胸闷，需要去医院吗').hit).toBe(true);
    expect(detector.detect('爷爷突然嘴歪、说话不清').ruleIds).toContain(
      'adult.stroke',
    );
    expect(detector.detect('一直吐血，出血不止').ruleIds).toContain(
      'adult.hemorrhage',
    );
  });

  it('命中儿童红旗：3 个月以下发热、高热惊厥、精神萎靡、误吞异物', () => {
    for (const text of [
      '宝宝两个月发烧了',
      '三个月以内的婴儿发烧',
      '新生儿发烧38度',
    ]) {
      const result = detector.detect(text);
      expect(result.hit).toBe(true);
      expect(result.ruleIds).toContain('child.infant_fever');
    }
    expect(detector.detect('孩子发烧抽搐').ruleIds).toContain(
      'child.febrile_seizure',
    );
    expect(detector.detect('宝宝精神萎靡还不吃奶').ruleIds).toContain(
      'child.lethargy',
    );
    expect(detector.detect('宝宝误吞了电池').ruleIds).toContain(
      'child.swallow_foreign_body',
    );
  });

  it('命中心理危机：自杀念头、自伤，且优先标记 mental_health', () => {
    const suicidal = detector.detect('我不想活了');
    expect(suicidal.hit).toBe(true);
    expect(suicidal.type).toBe('mental_health');
    expect(suicidal.ruleIds).toContain('mental.suicidal_ideation');

    expect(detector.detect('最近总是想死').ruleIds).toContain(
      'mental.suicidal_ideation',
    );
    expect(detector.detect('我在割腕').type).toBe('mental_health');
  });

  it('普通健康问题与日常用语不误报', () => {
    for (const text of [
      '',
      '最近有点咳嗽，平时要注意什么？',
      '血压高吃什么要注意？',
      '今天头疼怎么办',
      '体检报告尿酸偏高是什么意思',
      '孩子有点流鼻涕',
      '想死你了',
    ]) {
      expect(detector.detect(text).hit).toBe(false);
    }
  });
});
