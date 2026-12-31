import {
  ageInYears,
  formatDateOnly,
  isFutureDateOnly,
  isValidDateOnly,
  isUnder14,
  parseDateOnly,
  todayInShanghai,
} from './member-date.js';

describe('member-date', () => {
  const now = new Date('2026-12-31T04:00:00.000Z'); // 北京时间 2026-12-31 12:00

  it('isValidDateOnly 校验真实日历日期', () => {
    expect(isValidDateOnly('2020-02-29')).toBe(true);
    expect(isValidDateOnly('2021-02-29')).toBe(false);
    expect(isValidDateOnly('2026-02-30')).toBe(false);
    expect(isValidDateOnly('2026-13-01')).toBe(false);
    expect(isValidDateOnly('2026-1-1')).toBe(false);
  });

  it('todayInShanghai 按北京时间取当天日期', () => {
    expect(todayInShanghai(new Date('2026-12-31T16:30:00.000Z'))).toBe(
      '2027-01-01',
    );
    expect(todayInShanghai(now)).toBe('2026-12-31');
  });

  it('isFutureDateOnly 正确判断未来日期', () => {
    expect(isFutureDateOnly('2027-01-01', now)).toBe(true);
    expect(isFutureDateOnly('2026-12-31', now)).toBe(false);
  });

  it('ageInYears 与 isUnder14 按周岁判断（生日当天满 14 不算儿童）', () => {
    expect(ageInYears(parseDateOnly('2012-12-31'), now)).toBe(14);
    expect(isUnder14(parseDateOnly('2012-12-31'), now)).toBe(false);
    expect(isUnder14(parseDateOnly('2013-01-01'), now)).toBe(true);
    expect(isUnder14(parseDateOnly('2012-12-30'), now)).toBe(false);
    expect(isUnder14(parseDateOnly('1990-01-01'), now)).toBe(false);
    expect(formatDateOnly(parseDateOnly('2013-01-01'))).toBe('2013-01-01');
  });
});
