/// 健康档案项类型（与后端 member_health_items.type 常量一致）。
class HealthItemTypes {
  const HealthItemTypes._();

  static const int allergy = 1;
  static const int chronic = 2;
  static const int medication = 3;
  static const int surgery = 4;
  static const int vaccine = 5;
  static const int familyHistory = 6;

  static const List<int> all = [
    allergy,
    chronic,
    medication,
    surgery,
    vaccine,
    familyHistory,
  ];

  static String label(int type) {
    switch (type) {
      case allergy:
        return '过敏';
      case chronic:
        return '慢病';
      case medication:
        return '用药';
      case surgery:
        return '手术';
      case vaccine:
        return '疫苗';
      case familyHistory:
        return '家族史';
      default:
        return '其他';
    }
  }

  static String nameLabel(int type) {
    switch (type) {
      case allergy:
        return '过敏原名称';
      case chronic:
        return '疾病名称';
      case medication:
        return '药品名称';
      case surgery:
        return '手术名称';
      case vaccine:
        return '疫苗名称';
      case familyHistory:
        return '家族史名称';
      default:
        return '名称';
    }
  }

  static String nameHint(int type) {
    switch (type) {
      case allergy:
        return '例如：青霉素';
      case chronic:
        return '例如：高血压';
      case medication:
        return '例如：氨氯地平';
      case surgery:
        return '例如：阑尾切除术';
      case vaccine:
        return '例如：乙肝疫苗';
      case familyHistory:
        return '例如：父亲高血压';
      default:
        return '';
    }
  }
}

/// 健康档案项（member_health_items）。
class HealthItem {
  const HealthItem({
    required this.id,
    required this.type,
    required this.name,
    this.detail,
    this.status = 1,
    this.notedAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final int type;
  final String name;
  final Map<String, dynamic>? detail;

  /// 1 有效 / 0 已结束或停用
  final int status;

  /// YYYY-MM-DD
  final String? notedAt;
  final String? createdAt;
  final String? updatedAt;

  bool get isActive => status == 1;

  String get typeLabel => HealthItemTypes.label(type);

  /// 详情摘要（列表展示用）
  String? get detailSummary {
    final d = detail;
    if (d == null || d.isEmpty) return null;
    final parts = <String>[];
    void add(String label, String key, {String? suffix}) {
      final value = d[key];
      if (value is String && value.trim().isNotEmpty) {
        parts.add('$label：${value.trim()}${suffix ?? ''}');
      }
    }

    add('过敏反应', 'reaction');
    add('剂量', 'dose');
    add('频次', 'frequency');
    add('医院', 'hospital');
    add('亲属', 'relation');
    add('备注', 'note');
    return parts.isEmpty ? null : parts.join('；');
  }

  factory HealthItem.fromJson(Map<String, dynamic> json) => HealthItem(
        id: json['id'].toString(),
        type: (json['type'] as num).toInt(),
        name: json['name'] as String,
        detail: json['detail'] is Map
            ? Map<String, dynamic>.from(json['detail'] as Map)
            : null,
        status: (json['status'] as num?)?.toInt() ?? 1,
        notedAt: json['notedAt'] as String?,
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}
