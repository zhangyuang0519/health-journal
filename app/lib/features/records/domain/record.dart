import '../../members/domain/date_only.dart';

/// 记录类型（与后端 records.type 常量一致）。
class RecordTypes {
  const RecordTypes._();

  static const int checkup = 1;
  static const int visit = 2;
  static const int revisit = 3;
  static const int dailyMeasure = 4;
  static const int medication = 5;

  static const List<int> all = [
    checkup,
    visit,
    revisit,
    dailyMeasure,
    medication,
  ];

  static String label(int type) {
    switch (type) {
      case checkup:
        return '体检报告';
      case visit:
        return '就诊记录';
      case revisit:
        return '复诊提醒';
      case dailyMeasure:
        return '日常测量';
      case medication:
        return '用药记录';
      default:
        return '健康记录';
    }
  }
}

/// 指标项异常标记（与后端 record_items.flag 常量一致）。
class RecordFlags {
  const RecordFlags._();

  static const int normal = 0;
  static const int high = 1;
  static const int low = 2;
  static const int abnormal = 3;

  static String label(int? flag) {
    switch (flag) {
      case normal:
        return '正常';
      case high:
        return '偏高';
      case low:
        return '偏低';
      case abnormal:
        return '异常';
      default:
        return '';
    }
  }
}

/// 数值与参考范围比对：0 正常 / 1 偏高 / 2 偏低；无法判定返回 null。
/// 与后端 computeFlag 保持一致。
int? computeRecordFlag(
  num? valueNum,
  num? refMin,
  num? refMax,
) {
  if (valueNum == null) return null;
  final value = valueNum.toDouble();
  final hasMin = refMin != null;
  final hasMax = refMax != null;
  if (!hasMin && !hasMax) return null;
  if (hasMin && value < refMin.toDouble()) return RecordFlags.low;
  if (hasMax && value > refMax.toDouble()) return RecordFlags.high;
  return RecordFlags.normal;
}

double? _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// 记录指标项（record_items）。
class RecordItem {
  const RecordItem({
    required this.id,
    this.metricId,
    this.rawName,
    required this.name,
    this.category,
    this.valueNum,
    this.valueText,
    this.unit,
    this.refMin,
    this.refMax,
    this.refText,
    this.flag,
    this.confidence,
  });

  final String id;
  final String? metricId;
  final String? rawName;
  final String name;
  final String? category;
  final double? valueNum;
  final String? valueText;
  final String? unit;
  final double? refMin;
  final double? refMax;
  final String? refText;
  final int? flag;
  final double? confidence;

  bool get isAbnormal => flag != null && flag != RecordFlags.normal;
  String get flagLabel => RecordFlags.label(flag);

  String get valueDisplay {
    if (valueNum != null) return formatNumber(valueNum!);
    return valueText ?? '';
  }

  String get refDisplay {
    final text = refText?.trim();
    if (text != null && text.isNotEmpty) return text;
    if (refMin != null && refMax != null) {
      return '${formatNumber(refMin!)}–${formatNumber(refMax!)}';
    }
    if (refMax != null) return '<${formatNumber(refMax!)}';
    if (refMin != null) return '>${formatNumber(refMin!)}';
    return '';
  }

  factory RecordItem.fromJson(Map<String, dynamic> json) => RecordItem(
        id: json['id'].toString(),
        metricId: json['metricId']?.toString(),
        rawName: json['rawName'] as String?,
        name: json['name'] as String? ?? '',
        category: json['category'] as String?,
        valueNum: _toDouble(json['valueNum']),
        valueText: json['valueText'] as String?,
        unit: json['unit'] as String?,
        refMin: _toDouble(json['refMin']),
        refMax: _toDouble(json['refMax']),
        refText: json['refText'] as String?,
        flag: (json['flag'] as num?)?.toInt(),
        confidence: _toDouble(json['confidence']),
      );
}

/// 健康记录（records）。
class HealthRecord {
  const HealthRecord({
    required this.id,
    required this.memberId,
    required this.type,
    this.title,
    required this.occurredAt,
    this.facility,
    this.department,
    this.doctor,
    this.diagnosis,
    this.notes,
    this.source = 2,
    this.status = 2,
    this.extra,
    this.items = const [],
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String memberId;
  final int type;
  final String? title;
  final DateTime occurredAt;
  final String? facility;
  final String? department;
  final String? doctor;

  /// 医生原文（字段名沿用后端 diagnosis）
  final String? diagnosis;
  final String? notes;

  /// 1 拍照识别 / 2 手动
  final int source;

  /// 1 待确认 / 2 已确认
  final int status;
  final Map<String, dynamic>? extra;
  final List<RecordItem> items;
  final String? createdAt;
  final String? updatedAt;

  String get typeLabel => RecordTypes.label(type);

  String? extraString(String key) {
    final value = extra?[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  int get abnormalItemCount =>
      items.where((item) => item.isAbnormal).length;

  String get displayTitle {
    final t = title?.trim();
    if (t != null && t.isNotEmpty) return t;
    switch (type) {
      case RecordTypes.checkup:
        final f = facility?.trim();
        return (f != null && f.isNotEmpty) ? '$f 体检' : '体检报告';
      case RecordTypes.visit:
        final parts = [facility, department]
            .where((s) => s != null && s.trim().isNotEmpty)
            .map((s) => s!.trim())
            .toList();
        return parts.isEmpty ? '就诊记录' : parts.join(' · ');
      case RecordTypes.revisit:
        return '复诊提醒';
      case RecordTypes.dailyMeasure:
        return '日常测量';
      case RecordTypes.medication:
        return extraString('drugName') ?? '用药记录';
      default:
        return '健康记录';
    }
  }

  String? get summary {
    switch (type) {
      case RecordTypes.checkup:
        if (items.isEmpty) return null;
        final abnormal = abnormalItemCount;
        return abnormal > 0
            ? '${items.length} 项指标 · $abnormal 项异常'
            : '${items.length} 项指标';
      case RecordTypes.visit:
        final d = diagnosis?.trim();
        if (d != null && d.isNotEmpty) return d;
        return notes?.trim().isNotEmpty == true ? notes!.trim() : null;
      case RecordTypes.revisit:
        final remindAt = extraString('remindAt');
        return remindAt == null ? null : '提醒日期 $remindAt';
      case RecordTypes.dailyMeasure:
        if (items.isEmpty) return null;
        return items
            .map((item) => [
                  item.name,
                  item.valueDisplay,
                  if (item.unit != null && item.unit!.isNotEmpty) item.unit!,
                ].join(' '))
            .join('，');
      case RecordTypes.medication:
        final parts = [extraString('dose'), extraString('frequency')]
            .whereType<String>()
            .toList();
        return parts.isEmpty ? null : parts.join(' · ');
      default:
        return null;
    }
  }

  factory HealthRecord.fromJson(Map<String, dynamic> json) => HealthRecord(
        id: json['id'].toString(),
        memberId: json['memberId'].toString(),
        type: (json['type'] as num).toInt(),
        title: json['title'] as String?,
        occurredAt: DateTime.parse(json['occurredAt'] as String),
        facility: json['facility'] as String?,
        department: json['department'] as String?,
        doctor: json['doctor'] as String?,
        diagnosis: json['diagnosis'] as String?,
        notes: json['notes'] as String?,
        source: (json['source'] as num?)?.toInt() ?? 2,
        status: (json['status'] as num?)?.toInt() ?? 2,
        extra: json['extra'] is Map
            ? Map<String, dynamic>.from(json['extra'] as Map)
            : null,
        items: (json['items'] as List?)
                ?.whereType<Map>()
                .map((e) => RecordItem.fromJson(Map<String, dynamic>.from(e)))
                .toList(growable: false) ??
            const [],
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}

/// 数值展示：最多 4 位小数，去掉末尾多余的 0。
String formatNumber(num value) {
  var text = value.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  text = text.replaceFirst(RegExp(r'\.$'), '');
  return text;
}

/// 记录发生时间展示：
/// - 日期型记录（UTC 零点）只显示 YYYY-MM-DD
/// - 带具体时间的记录换算到本地时间显示 YYYY-MM-DD HH:mm
String formatRecordOccurredAt(DateTime occurredAt) {
  final utc = occurredAt.toUtc();
  if (utc.hour == 0 && utc.minute == 0 && utc.second == 0) {
    return formatDateOnlyDate(utc);
  }
  final local = occurredAt.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${formatDateOnlyDate(local)} ${two(local.hour)}:${two(local.minute)}';
}

/// 记录发生时间的日期部分（YYYY-MM-DD），用于表单回填。
String formatRecordDateOnly(DateTime occurredAt) {
  final utc = occurredAt.toUtc();
  if (utc.hour == 0 && utc.minute == 0 && utc.second == 0) {
    return formatDateOnlyDate(utc);
  }
  return formatDateOnlyDate(occurredAt.toLocal());
}
