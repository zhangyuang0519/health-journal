/// 解析 YYYY-MM-DD 为本地日期（拒绝 2026-02-30 等不存在的日期）。
DateTime? parseDateOnlyText(String value) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  return date;
}

String formatDateOnlyDate(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

/// 根据 YYYY-MM-DD 出生日期计算周岁年龄；日期非法或未来日期返回 null。
int? ageInYearsFromDateOnly(String? birthDate, {DateTime? now}) {
  if (birthDate == null || birthDate.trim().isEmpty) return null;
  final birth = parseDateOnlyText(birthDate);
  if (birth == null) return null;
  final today = now ?? DateTime.now();
  var age = today.year - birth.year;
  if (today.month < birth.month ||
      (today.month == birth.month && today.day < birth.day)) {
    age -= 1;
  }
  return age < 0 ? null : age;
}
