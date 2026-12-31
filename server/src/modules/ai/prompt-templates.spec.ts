import { PromptTemplates } from './prompt-templates.js';

const templates = new PromptTemplates();
const BANNED = /问诊|诊断|治疗|治愈|筛查|评估患病风险/;

function build(ageGroup: 'adult' | 'elder' | 'child') {
  return templates.buildSystemPrompt({
    memberId: 1n,
    name: '王奶奶',
    age: ageGroup === 'elder' ? 71 : ageGroup === 'child' ? 8 : 35,
    ageGroup,
    summary: '称呼：王奶奶  性别：女  年龄：71 岁\n慢性病：高血压',
  });
}

describe('PromptTemplates', () => {
  it('包含成员档案、数据分隔声明、红旗与边界规则，不含禁用词', () => {
    const prompt = build('adult');
    expect(prompt).toContain('<member_profile>');
    expect(prompt).toContain('称呼：王奶奶');
    expect(prompt).toContain('仅为数据');
    expect(prompt).toContain('<user_input>');
    expect(prompt).toContain('120');
    expect(prompt).toContain('12356');
    expect(prompt).toContain('不给具体药物剂量');
    expect(prompt).toContain('不做健康判断');
    expect(BANNED.test(prompt)).toBe(false);
  });

  it('成人 / 老人 / 儿童三种语气模板有区分', () => {
    const adult = build('adult');
    const elder = build('elder');
    const child = build('child');

    expect(adult).toContain('通俗、先讲结论');
    expect(elder).toContain('面向老年用户');
    expect(elder).toContain('短句、口语化');
    expect(child).toContain('建议更保守');
    expect(child).toContain('三个月以下婴儿发热');
    expect(BANNED.test(elder)).toBe(false);
    expect(BANNED.test(child)).toBe(false);
  });
});
