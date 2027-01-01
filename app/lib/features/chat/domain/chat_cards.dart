/// 步骤 19：AI 回答附带的结构化卡片（快捷记录卡片 / 记入档案提议）。
class QuickRecordCardItem {
  const QuickRecordCardItem({
    this.code,
    required this.name,
    required this.value,
    this.unit,
  });

  /// 日常测量字段编码：SBP / DBP / GLU / BW / BT / HR
  final String? code;
  final String name;
  final String value;
  final String? unit;

  factory QuickRecordCardItem.fromJson(Map<String, dynamic> json) =>
      QuickRecordCardItem(
        code: json['code'] as String?,
        name: json['name'] as String? ?? '',
        value: json['value']?.toString() ?? '',
        unit: json['unit'] as String?,
      );
}

/// 快捷记录卡片：点击后预填对应录入表单。
class QuickRecordCard {
  const QuickRecordCard({
    required this.id,
    required this.recordType,
    this.dailyKind,
    required this.title,
    required this.items,
    this.note,
  });

  final String id;

  /// 1 体检报告 / 4 日常测量
  final int recordType;

  /// 仅 recordType=4：bp / glu / weight / temp / hr
  final String? dailyKind;
  final String title;
  final List<QuickRecordCardItem> items;
  final String? note;

  /// 卡片上的预填摘要
  String get summary => items
      .map(
        (item) => '${item.name} ${item.value}'
            '${item.unit == null || item.unit!.isEmpty ? '' : ' ${item.unit}'}',
      )
      .join('，');

  factory QuickRecordCard.fromJson(Map<String, dynamic> json) => QuickRecordCard(
        id: json['id']?.toString() ?? '',
        recordType: (json['recordType'] as num?)?.toInt() ?? 1,
        dailyKind: json['dailyKind'] as String?,
        title: json['title'] as String? ?? '快捷记录',
        items: (json['items'] as List<dynamic>?)
                ?.whereType<Map>()
                .map(
                  (raw) => QuickRecordCardItem.fromJson(
                    Map<String, dynamic>.from(raw),
                  ),
                )
                .where((item) => item.name.isNotEmpty && item.value.isNotEmpty)
                .toList(growable: false) ??
            const <QuickRecordCardItem>[],
        note: json['note'] as String?,
      );
}

/// 记入档案提议（过敏史 / 长期用药），需用户确认后才入库。
class ProfileProposal {
  const ProfileProposal({
    required this.id,
    required this.itemType,
    required this.name,
    this.detail,
    this.status = 'pending',
    this.itemId,
  });

  final String id;

  /// 1 过敏史 / 3 长期用药
  final int itemType;
  final String name;
  final Map<String, dynamic>? detail;

  /// pending / confirmed / dismissed
  final String status;
  final String? itemId;

  bool get isPending => status == 'pending';
  bool get isConfirmed => status == 'confirmed';
  bool get isDismissed => status == 'dismissed';

  String get typeLabel => switch (itemType) {
        1 => '过敏史',
        3 => '长期用药',
        _ => '健康档案',
      };

  String get detailSummary {
    final d = detail;
    if (d == null || d.isEmpty) return '';
    final parts = <String>[];
    void add(String label, String key) {
      final value = d[key];
      if (value is String && value.trim().isNotEmpty) {
        parts.add('$label：${value.trim()}');
      }
    }

    add('反应', 'reaction');
    add('剂量', 'dose');
    add('频次', 'frequency');
    add('备注', 'note');
    return parts.join('；');
  }

  factory ProfileProposal.fromJson(Map<String, dynamic> json) =>
      ProfileProposal(
        id: json['id']?.toString() ?? '',
        itemType: (json['itemType'] as num?)?.toInt() ?? 1,
        name: json['name'] as String? ?? '',
        detail: json['detail'] is Map
            ? Map<String, dynamic>.from(json['detail'] as Map)
            : null,
        status: json['status'] as String? ?? 'pending',
        itemId: json['itemId']?.toString(),
      );
}
