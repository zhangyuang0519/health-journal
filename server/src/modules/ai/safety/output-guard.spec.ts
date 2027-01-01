import { OutputGuard } from './output-guard.js';

const BANNED = /问诊|诊断|治疗|治愈|筛查|评估患病风险/;
const DOSE_UNIT =
  /\d+(?:\.\d+)?\s*(?:mg|毫克|g|克|ml|毫升|片|粒|袋|颗|支|滴)/i;

describe('OutputGuard', () => {
  const guard = new OutputGuard();

  it('AGENTS §5 六个禁用词替换为合规表述', () => {
    const input =
      '建议线上问诊，诊断后治疗，治愈率因情况而异；筛查和评估患病风险请找医生。';
    const output = guard.filter(input);

    expect(BANNED.test(output)).toBe(false);
    expect(output).toContain('线上咨询');
    expect(output).toContain('健康判断');
    expect(output).toContain('处理');
    expect(output).toContain('好转');
    expect(output).toContain('检查');
    expect(output).toContain('健康参考');
  });

  it('药物剂量、频次、疗程替换为“请遵医嘱”，不残留剂量表述', () => {
    const output = guard.filter(
      '布洛芬每次 200mg，每日三次，连用 3 天；如果胃不舒服可以饭后服。',
    );
    expect(DOSE_UNIT.test(output)).toBe(false);
    expect(output).not.toContain('每日三次');
    expect(output).not.toContain('连用 3 天');
    expect(output).toContain('请遵医嘱');
    expect(output).toContain('饭后服');

    const pieces = guard.filter('每次吃 2 片，一天两次。');
    expect(pieces).not.toContain('2 片');
    expect(pieces).not.toContain('一天两次');
    expect(pieces).toContain('请遵医嘱');

    const nightly = guard.filter(
      '孟鲁司特钠咀嚼片通常每晚服用一次，具体请按药品说明书。',
    );
    expect(nightly).not.toContain('每晚服用一次');
    expect(nightly).toContain('请遵医嘱');
  });

  it('用药时长上限表述（疗程）替换为“请遵医嘱”，不误伤症状持续时间', () => {
    const output = guard.filter(
      '一般建议退烧用药不超过 3 天、止痛不超过 5 天，症状不缓解应就医；如果高热超过 3 天请及时就诊。',
    );
    expect(output).not.toContain('不超过 3 天');
    expect(output).not.toContain('不超过 5 天');
    expect(output).toContain('请遵医嘱');
    // 症状持续时间描述不属于用药疗程，保留
    expect(output).toContain('高热超过 3 天');
  });

  it('药物语境下的规格/浓度数字（mg/ml、g/片）替换为“请遵医嘱”', () => {
    const output = guard.filter(
      '布洛芬混悬液不同厂家浓度不同（比如常见的 20mg/ml 和 40mg/ml），请按说明书服用。',
    );
    expect(output).not.toMatch(/\d+\s*mg/i);
    expect(output).not.toContain('20mg/ml');
    expect(output).not.toContain('40mg/ml');
    expect(output).toContain('请遵医嘱');
  });

  it('不误伤检查单位与健康数值：mmHg、mmol/L、g/L、mg/dL、℃、次/分', () => {
    const input =
      '血压 130/85 mmHg，血糖 8.2 mmol/L（100 mg/dL），血红蛋白 120 g/L，体温 38.5℃，心率 76 次/分。建议多喝温水，每天测量血压 2 次。';
    expect(guard.filter(input)).toBe(input);
  });

  it('无药物语境时不改写普通频率描述', () => {
    const input = '建议每天散步 2 次，每次 30 分钟。';
    expect(guard.filter(input)).toBe(input);
  });

  it('按句缓冲的流式过滤：禁用词/剂量被分块切碎也不会穿透', () => {
    const filter = guard.createStreamFilter();

    expect(filter.push('建议先不要诊')).toBe('');
    expect(filter.push('断，多喝水。')).toBe('建议先不要健康判断，多喝水。');
    expect(filter.flush()).toBe('');

    const doseFilter = guard.createStreamFilter();
    expect(doseFilter.push('每次吃 2')).toBe('');
    expect(doseFilter.push('00m')).toBe('');
    const sentence = doseFilter.push('g，每日两次。');
    expect(DOSE_UNIT.test(sentence)).toBe(false);
    expect(sentence).not.toContain('每日两次');
    expect(sentence).toContain('请遵医嘱');
    expect(doseFilter.flush()).toBe('');

    const multi = guard.createStreamFilter();
    expect(multi.push('第一句。第二')).toBe('第一句。');
    expect(multi.push('句！')).toBe('第二句！');
    expect(multi.flush()).toBe('');

    const tail = guard.createStreamFilter();
    expect(tail.push('最后 500mg')).toBe('');
    const flushed = tail.flush();
    expect(flushed).not.toContain('500mg');
    expect(flushed).toContain('请遵医嘱');
  });
});
