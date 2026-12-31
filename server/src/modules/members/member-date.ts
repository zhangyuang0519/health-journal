const SHANGHAI_DATE = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Shanghai',
});

/** 日期（DATE 字段存 UTC 零点）格式化为 YYYY-MM-DD */
export function formatDateOnly(date: Date): string {
  return date.toISOString().slice(0, 10);
}

/** 校验 YYYY-MM-DD 是真实存在的日期（拒绝 2026-02-30 这类日期） */
export function isValidDateOnly(value: string): boolean {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return false;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const date = new Date(Date.UTC(year, month - 1, day));
  return (
    date.getUTCFullYear() === year &&
    date.getUTCMonth() === month - 1 &&
    date.getUTCDate() === day
  );
}

export function parseDateOnly(value: string): Date {
  const [year, month, day] = value.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, day));
}

/** 按北京时间取“今天”的 YYYY-MM-DD */
export function todayInShanghai(now = new Date()): string {
  return SHANGHAI_DATE.format(now);
}

export function isFutureDateOnly(value: string, now = new Date()): boolean {
  return value > todayInShanghai(now);
}

/** 周岁年龄（按北京时间自然日计算） */
export function ageInYears(birthDate: Date, now = new Date()): number {
  const [by, bm, bd] = formatDateOnly(birthDate).split('-').map(Number);
  const [ty, tm, td] = todayInShanghai(now).split('-').map(Number);
  let age = ty - by;
  if (tm < bm || (tm === bm && td < bd)) age -= 1;
  return age;
}

/** 儿童定义：未满 14 周岁（设计文档 3.2 / 3.3） */
export function isUnder14(birthDate: Date, now = new Date()): boolean {
  return ageInYears(birthDate, now) < 14;
}
