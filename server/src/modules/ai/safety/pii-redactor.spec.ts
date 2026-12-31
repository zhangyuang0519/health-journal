import { PiiRedactor } from './pii-redactor.js';

describe('PiiRedactor', () => {
  const redactor = new PiiRedactor();

  it('替换手机号与身份证号，保留普通文本', () => {
    expect(redactor.redact('我电话 13800138000，头疼两天了')).toBe(
      '我电话 [手机号已隐藏]，头疼两天了',
    );
    expect(redactor.redact('身份证 11010519491231002X 请查')).toBe(
      '身份证 [身份证号已隐藏] 请查',
    );
    expect(redactor.redact('血压 130/85，心率 76')).toBe('血压 130/85，心率 76');
  });

  it('多个号码都替换；不误伤较短数字', () => {
    expect(
      redactor.redact('13800138000 和 13900139000，编号 12345678901'),
    ).toBe('[手机号已隐藏] 和 [手机号已隐藏]，编号 12345678901');
  });

  it('18 位身份证号不会被拆成手机号', () => {
    const result = redactor.redact('110105194912310021');
    expect(result).toBe('[身份证号已隐藏]');
  });
});
