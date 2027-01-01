import '../../members/domain/date_only.dart';

/// 指标参考范围规则（与后端 metrics.ref_rules 一致）。
class MetricRefRule {
  const MetricRefRule({
    required this.sex,
    required this.ageMin,
    required this.ageMax,
    this.min,
    this.max,
    required this.text,
  });

  /// all / male / female
  final String sex;
  final int ageMin;
  final int ageMax;
  final double? min;
  final double? max;
  final String text;

  factory MetricRefRule.fromJson(Map<String, dynamic> json) => MetricRefRule(
        sex: json['sex'] as String? ?? 'all',
        ageMin: (json['ageMin'] as num?)?.toInt() ?? 0,
        ageMax: (json['ageMax'] as num?)?.toInt() ?? 150,
        min: (json['min'] as num?)?.toDouble(),
        max: (json['max'] as num?)?.toDouble(),
        text: json['text'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'sex': sex,
        'ageMin': ageMin,
        'ageMax': ageMax,
        if (min != null) 'min': min,
        if (max != null) 'max': max,
        'text': text,
      };
}

/// 标准指标（metrics 词典）。
class Metric {
  const Metric({
    required this.id,
    required this.code,
    required this.name,
    this.aliases = const [],
    this.category,
    this.defaultUnit,
    this.conversions = const {},
    this.isTrendable = true,
    this.refRules = const [],
  });

  final String id;
  final String code;
  final String name;
  final List<String> aliases;
  final String? category;
  final String? defaultUnit;

  /// 单位换算系数：其单位数值 × factor = 默认单位数值
  final Map<String, double> conversions;
  final bool isTrendable;
  final List<MetricRefRule> refRules;

  factory Metric.fromJson(Map<String, dynamic> json) => Metric(
        id: json['id'].toString(),
        code: json['code'] as String? ?? '',
        name: json['name'] as String? ?? '',
        aliases: (json['aliases'] as List?)
                ?.whereType<String>()
                .toList(growable: false) ??
            const [],
        category: json['category'] as String?,
        defaultUnit: json['defaultUnit'] as String?,
        conversions: _parseConversions(json['conversions']),
        isTrendable: json['isTrendable'] != false,
        refRules: (json['refRules'] as List?)
                ?.whereType<Map>()
                .map((e) => MetricRefRule.fromJson(Map<String, dynamic>.from(e)))
                .toList(growable: false) ??
            const [],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'aliases': aliases,
        'category': category,
        'defaultUnit': defaultUnit,
        'conversions': conversions,
        'isTrendable': isTrendable,
        'refRules': refRules.map((rule) => rule.toJson()).toList(),
      };

  static Map<String, double> _parseConversions(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, double>{};
    raw.forEach((key, value) {
      if (value is num && value > 0) {
        result[key.toString()] = value.toDouble();
      }
    });
    return result;
  }

  /// 按成员性别与年龄匹配参考范围规则；与后端 resolveRefRule 保持一致。
  MetricRefRule? resolveRefRule({
    required int gender,
    String? birthDate,
    DateTime? now,
  }) {
    if (refRules.isEmpty) return null;
    final sex = gender == 1
        ? 'male'
        : gender == 2
            ? 'female'
            : null;
    final age = ageInYearsFromDateOnly(birthDate, now: now);

    final candidates = refRules.where((rule) {
      if (rule.sex != 'all') {
        if (sex == null || rule.sex != sex) return false;
      }
      if (age != null && (age < rule.ageMin || age > rule.ageMax)) {
        return false;
      }
      return true;
    }).toList();
    if (candidates.isEmpty) return null;

    int sexRank(MetricRefRule rule) =>
        sex != null && rule.sex == sex ? 0 : 1;
    candidates.sort((a, b) {
      final bySex = sexRank(a) - sexRank(b);
      if (bySex != 0) return bySex;
      return (a.ageMax - a.ageMin) - (b.ageMax - b.ageMin);
    });
    return candidates.first;
  }
}
