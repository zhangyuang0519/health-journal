import '../../chat/domain/chat_cards.dart';

/// 预填指标项（体检报告表单用）。
class RecordPrefillItem {
  const RecordPrefillItem({
    required this.name,
    required this.value,
    this.unit,
  });

  final String name;
  final String value;
  final String? unit;
}

/// 快捷记录卡片带来的表单预填数据（步骤 19）。
class RecordPrefill {
  const RecordPrefill({
    this.dailyKind,
    this.values = const <String, String>{},
    this.items = const <RecordPrefillItem>[],
    this.note,
  });

  /// 日常测量类型：bp / glu / weight / temp / hr
  final String? dailyKind;

  /// 日常测量字段值：sbp / dbp / glu / weight / temp / hr
  final Map<String, String> values;

  /// 体检报告指标项
  final List<RecordPrefillItem> items;
  final String? note;

  factory RecordPrefill.fromQuickRecordCard(QuickRecordCard card) {
    if (card.recordType == 4 && card.dailyKind != null) {
      final kind = card.dailyKind!;
      final values = <String, String>{};
      for (var index = 0; index < card.items.length; index += 1) {
        final item = card.items[index];
        final key = _dailyFieldKey(item.code, item.name, kind, index);
        if (key != null) values[key] = item.value;
      }
      return RecordPrefill(dailyKind: kind, values: values, note: card.note);
    }
    return RecordPrefill(
      items: [
        for (final item in card.items)
          RecordPrefillItem(name: item.name, value: item.value, unit: item.unit),
      ],
      note: card.note,
    );
  }
}

String? _dailyFieldKey(
  String? code,
  String name,
  String kind,
  int index,
) {
  switch (code?.toUpperCase()) {
    case 'SBP':
      return 'sbp';
    case 'DBP':
      return 'dbp';
    case 'GLU':
      return 'glu';
    case 'BW':
      return 'weight';
    case 'BT':
      return 'temp';
    case 'HR':
      return 'hr';
  }
  if (kind == 'bp') {
    if (name.contains('舒张') || name.contains('低压')) return 'dbp';
    if (name.contains('收缩') || name.contains('高压')) return 'sbp';
    return index == 0 ? 'sbp' : 'dbp';
  }
  return switch (kind) {
    'glu' => 'glu',
    'weight' => 'weight',
    'temp' => 'temp',
    'hr' => 'hr',
    _ => null,
  };
}
