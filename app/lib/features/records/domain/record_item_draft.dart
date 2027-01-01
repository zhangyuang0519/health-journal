import 'metric.dart';
import 'record.dart';

/// 指标项当前生效的参考范围。
class EffectiveReference {
  const EffectiveReference({this.min, this.max, this.text});

  final double? min;
  final double? max;
  final String? text;

  bool get isEmpty =>
      min == null &&
      max == null &&
      (text == null || text!.trim().isEmpty);

  String get display {
    final t = text?.trim();
    if (t != null && t.isNotEmpty) return t;
    if (min != null && max != null) {
      return '${formatNumber(min!)}–${formatNumber(max!)}';
    }
    if (max != null) return '<${formatNumber(max!)}';
    if (min != null) return '>${formatNumber(min!)}';
    return '';
  }
}

/// 录入表单里可编辑的一条指标项（体检报告 / 日常测量共用）。
///
/// 与后端标准化逻辑保持一致：
/// - refsAuto=true 且已选标准指标：参考范围按成员性别/年龄从词典规则解析，
///   保存时不发送 refMin/refMax，由后端用同一规则计算
/// - 用户手工改过参考范围（如按报告印刷值）：refsAuto=false，保存时随请求发送
/// - 单位可换算且未指定印刷范围时，按默认单位换算后再比对
class RecordItemDraft {
  RecordItemDraft({
    this.metric,
    this.metricId,
    this.name = '',
    this.rawName = '',
    this.category = '',
    this.valueText = '',
    this.unit,
    this.refMin,
    this.refMax,
    this.refText,
    this.refsAuto = false,
    required this.memberGender,
    this.memberBirthDate,
    this.now,
  }) {
    if (metric == null) {
      refsAuto = false;
    }
  }

  Metric? metric;
  String? metricId;
  String name;
  String rawName;
  String category;
  String valueText;
  String? unit;
  double? refMin;
  double? refMax;
  String? refText;

  /// true：参考范围由词典规则自动得出；false：使用上面手工字段（印刷值/自定义）
  bool refsAuto;

  final int memberGender;
  final String? memberBirthDate;
  final DateTime? now;

  factory RecordItemDraft.fromMetric(
    Metric metric, {
    required int memberGender,
    String? memberBirthDate,
    DateTime? now,
  }) =>
      RecordItemDraft(
        metric: metric,
        metricId: metric.id,
        name: metric.name,
        rawName: metric.name,
        category: metric.category ?? '',
        unit: metric.defaultUnit,
        refsAuto: true,
        memberGender: memberGender,
        memberBirthDate: memberBirthDate,
        now: now,
      );

  factory RecordItemDraft.fromRecordItem(
    RecordItem item, {
    required int memberGender,
    String? memberBirthDate,
    DateTime? now,
  }) =>
      RecordItemDraft(
        metricId: item.metricId,
        name: item.name,
        rawName: item.rawName ?? item.name,
        category: item.category ?? '',
        valueText: item.valueNum != null
            ? formatNumber(item.valueNum!)
            : (item.valueText ?? ''),
        unit: item.unit,
        refMin: item.refMin,
        refMax: item.refMax,
        refText: item.refText,
        refsAuto: false,
        memberGender: memberGender,
        memberBirthDate: memberBirthDate,
        now: now,
      );

  factory RecordItemDraft.fromJson(
    Map<String, dynamic> json, {
    required int memberGender,
    String? memberBirthDate,
    DateTime? now,
  }) {
    final rawMetric = json['metric'];
    final metric = rawMetric is Map
        ? Metric.fromJson(Map<String, dynamic>.from(rawMetric))
        : null;
    return RecordItemDraft(
      metric: metric,
      metricId: json['metricId']?.toString(),
      name: json['name'] as String? ?? '',
      rawName: json['rawName'] as String? ?? '',
      category: json['category'] as String? ?? '',
      valueText: json['valueText'] as String? ?? '',
      unit: json['unit'] as String?,
      refMin: (json['refMin'] as num?)?.toDouble(),
      refMax: (json['refMax'] as num?)?.toDouble(),
      refText: json['refText'] as String?,
      refsAuto: json['refsAuto'] == true,
      memberGender: memberGender,
      memberBirthDate: memberBirthDate,
      now: now,
    );
  }

  Map<String, dynamic> toJson() => {
        'metric': metric?.toJson(),
        'metricId': metricId,
        'name': name,
        'rawName': rawName,
        'category': category,
        'valueText': valueText,
        'unit': unit,
        'refMin': refMin,
        'refMax': refMax,
        'refText': refText,
        'refsAuto': refsAuto,
      };

  double? get numericValue => double.tryParse(valueText.trim());

  String? get nonNumericText {
    final trimmed = valueText.trim();
    if (trimmed.isEmpty) return null;
    return numericValue == null ? trimmed : null;
  }

  bool get hasValue => valueText.trim().isNotEmpty;

  double? _convertedNumericValue() {
    final m = metric;
    final value = numericValue;
    if (value == null) return null;
    if (m == null) return value;
    final u = unit?.trim();
    if (u == null || u.isEmpty || u == m.defaultUnit) return value;
    final factor = m.conversions[u];
    if (factor == null) return value;
    return value * factor;
  }

  EffectiveReference get effectiveReference {
    final m = metric;
    if (refsAuto && m != null) {
      final rule = m.resolveRefRule(
        gender: memberGender,
        birthDate: memberBirthDate,
        now: now,
      );
      if (rule == null) return const EffectiveReference();
      final u = unit?.trim();
      final unitOk = u == null ||
          u.isEmpty ||
          u == m.defaultUnit ||
          m.conversions[u] != null;
      if (!unitOk) return const EffectiveReference();
      return EffectiveReference(min: rule.min, max: rule.max, text: rule.text);
    }
    return EffectiveReference(min: refMin, max: refMax, text: refText);
  }

  int? get flag {
    final value = numericValue;
    if (value == null) return null;
    final refs = effectiveReference;
    final compareValue =
        (refsAuto && metric != null) ? _convertedNumericValue() : value;
    return computeRecordFlag(compareValue, refs.min, refs.max);
  }

  /// 手工覆盖参考范围（按报告印刷值 / 自定义）
  void overrideReference({double? min, double? max, String? text}) {
    refMin = min;
    refMax = max;
    final trimmed = text?.trim();
    refText = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    refsAuto = false;
  }

  /// 应用「编辑指标」对话框的修改；参考范围有变化时转为手工范围。
  /// 自动范围只改了上下限时，丢弃旧的自动说明文字，改由新上下限展示。
  void applyEdit({
    required String name,
    required String unit,
    double? refMin,
    double? refMax,
    required String refText,
  }) {
    final currentRefs = effectiveReference;
    final initialText = (currentRefs.text ?? '').trim();
    final newText = refText.trim();
    final textUnchanged = newText == initialText;
    final refsChanged = refMin != currentRefs.min ||
        refMax != currentRefs.max ||
        (newText.isEmpty ? null : newText) !=
            (initialText.isEmpty ? null : initialText);
    final wasAuto = refsAuto;
    this.name = name;
    this.unit = unit.isEmpty ? null : unit;
    if (refsChanged) {
      final overrideText = (wasAuto && textUnchanged) ? null : newText;
      overrideReference(min: refMin, max: refMax, text: overrideText);
    }
  }

  /// 转为后端 RecordItemDto
  Map<String, dynamic> toPayload() {
    final trimmedName = name.trim();
    final finalName =
        trimmedName.isEmpty ? (metric?.name ?? '') : trimmedName;
    final numeric = numericValue;
    final text = nonNumericText;
    final trimmedUnit = unit?.trim();
    final payload = <String, dynamic>{
      'name': finalName,
      if (metricId != null && metricId!.isNotEmpty) 'metricId': metricId,
      if (rawName.trim().isNotEmpty) 'rawName': rawName.trim(),
      if (category.trim().isNotEmpty) 'category': category.trim(),
      'valueNum': ?numeric,
      'valueText': ?text,
      if (trimmedUnit != null && trimmedUnit.isNotEmpty) 'unit': trimmedUnit,
    };
    if (!refsAuto) {
      if (refMin != null) payload['refMin'] = refMin;
      if (refMax != null) payload['refMax'] = refMax;
      final t = refText?.trim();
      if (t != null && t.isNotEmpty) payload['refText'] = t;
    }
    return payload;
  }
}
