import 'record.dart';

double? _toDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// 可画趋势的指标摘要（GET /members/:id/metrics/trends）。
class TrendMetricSummary {
  const TrendMetricSummary({
    required this.code,
    required this.name,
    this.category,
    this.unit,
    required this.pointCount,
    required this.latestValue,
    this.latestFlag,
    required this.latestAt,
  });

  final String code;
  final String name;
  final String? category;
  final String? unit;
  final int pointCount;
  final double latestValue;
  final int? latestFlag;
  final DateTime latestAt;

  bool get isAbnormal =>
      latestFlag != null && latestFlag != RecordFlags.normal;

  String get latestFlagLabel => RecordFlags.label(latestFlag);

  String get latestValueDisplay {
    final value = formatNumber(latestValue);
    final u = unit?.trim();
    return (u == null || u.isEmpty) ? value : '$value $u';
  }

  factory TrendMetricSummary.fromJson(Map<String, dynamic> json) =>
      TrendMetricSummary(
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        category: json['category'] as String?,
        unit: json['unit'] as String?,
        pointCount: (json['pointCount'] as num?)?.toInt() ?? 0,
        latestValue: _toDouble(json['latestValue']) ?? 0,
        latestFlag: (json['latestFlag'] as num?)?.toInt(),
        latestAt: DateTime.parse(json['latestAt'] as String),
      );
}

/// 趋势图上的一个数据点。
class TrendPoint {
  const TrendPoint({
    required this.recordId,
    required this.recordType,
    this.recordTitle,
    required this.occurredAt,
    required this.valueNum,
    this.unit,
    this.sourceUnit,
    this.converted = false,
    this.refMin,
    this.refMax,
    this.refText,
    this.flag,
  });

  final String recordId;
  final int recordType;
  final String? recordTitle;
  final DateTime occurredAt;
  final double valueNum;
  final String? unit;

  /// 记录里原来的单位（converted=true 时与 unit 不同）
  final String? sourceUnit;
  final bool converted;
  final double? refMin;
  final double? refMax;
  final String? refText;
  final int? flag;

  bool get isAbnormal => flag != null && flag != RecordFlags.normal;

  String get valueDisplay => formatNumber(valueNum);

  String get flagLabel => RecordFlags.label(flag);

  String get refDisplay {
    final text = refText?.trim();
    if (text != null && text.isNotEmpty) return text;
    if (refMin != null && refMax != null) {
      return '${formatNumber(refMin!)}–${formatNumber(refMax!)}';
    }
    if (refMax != null) return '<${formatNumber(refMax!)}';
    if (refMin != null) return '≥${formatNumber(refMin!)}';
    return '';
  }

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
        recordId: json['recordId'].toString(),
        recordType: (json['recordType'] as num?)?.toInt() ?? 0,
        recordTitle: json['recordTitle'] as String?,
        occurredAt: DateTime.parse(json['occurredAt'] as String),
        valueNum: _toDouble(json['valueNum']) ?? 0,
        unit: json['unit'] as String?,
        sourceUnit: json['sourceUnit'] as String?,
        converted: json['converted'] == true,
        refMin: _toDouble(json['refMin']),
        refMax: _toDouble(json['refMax']),
        refText: json['refText'] as String?,
        flag: (json['flag'] as num?)?.toInt(),
      );
}

/// 参考区间带：优先取报告上印刷的参考范围，否则为词典默认范围。
class TrendReference {
  const TrendReference({
    this.min,
    this.max,
    this.text,
    required this.source,
  });

  final double? min;
  final double? max;
  final String? text;

  /// record / metric_default
  final String source;

  bool get isFromRecord => source == 'record';

  bool get hasBand => min != null && max != null;

  String get textDisplay {
    final t = text?.trim();
    if (t != null && t.isNotEmpty) return t;
    if (min != null && max != null) {
      return '${formatNumber(min!)}–${formatNumber(max!)}';
    }
    if (max != null) return '<${formatNumber(max!)}';
    if (min != null) return '≥${formatNumber(min!)}';
    return '';
  }

  factory TrendReference.fromJson(Map<String, dynamic> json) => TrendReference(
        min: _toDouble(json['min']),
        max: _toDouble(json['max']),
        text: json['text'] as String?,
        source: json['source'] as String? ?? '',
      );
}

/// 某指标的时间序列（GET /members/:id/metrics/:code/series）。
class TrendSeries {
  const TrendSeries({
    required this.code,
    required this.name,
    this.category,
    this.defaultUnit,
    this.unit,
    this.points = const [],
    this.reference,
    this.skippedPoints = 0,
  });

  final String code;
  final String name;
  final String? category;
  final String? defaultUnit;
  final String? unit;
  final List<TrendPoint> points;
  final TrendReference? reference;
  final int skippedPoints;

  bool get hasConvertedPoints => points.any((point) => point.converted);

  factory TrendSeries.fromJson(Map<String, dynamic> json) {
    final metric = json['metric'] is Map
        ? Map<String, dynamic>.from(json['metric'] as Map)
        : <String, dynamic>{};
    final referenceRaw = json['reference'];
    return TrendSeries(
      code: metric['code'] as String? ?? '',
      name: metric['name'] as String? ?? '',
      category: metric['category'] as String?,
      defaultUnit: metric['defaultUnit'] as String?,
      unit: json['unit'] as String?,
      points: (json['points'] as List?)
              ?.whereType<Map>()
              .map((e) => TrendPoint.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false) ??
          const [],
      reference: referenceRaw is Map
          ? TrendReference.fromJson(Map<String, dynamic>.from(referenceRaw))
          : null,
      skippedPoints: (json['skippedPoints'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 趋势图横轴短日期（MM-DD）。
String formatTrendShortDate(DateTime occurredAt) {
  final full = formatRecordDateOnly(occurredAt);
  return full.length >= 10 ? full.substring(5) : full;
}
