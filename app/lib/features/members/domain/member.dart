import '../../../core/current_member/current_member.dart';

/// 紧急联系人（服务端 AES-256-GCM 加密存储，仅家庭成员可见）。
class EmergencyContact {
  const EmergencyContact({required this.name, required this.phone});

  final String name;
  final String phone;

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        name: json['name'] as String,
        phone: json['phone'] as String,
      );

  Map<String, dynamic> toJson() => {'name': name, 'phone': phone};
}

/// 健康成员完整档案字段（步骤 10）。
class Member {
  const Member({
    required this.id,
    required this.name,
    this.relation,
    this.gender = 0,
    this.birthDate,
    this.heightCm,
    this.weightKg,
    this.bloodType,
    this.isManaged = false,
    this.isChild = false,
    this.emergencyContact,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? relation;

  /// 0 未知 / 1 男 / 2 女
  final int gender;

  /// YYYY-MM-DD
  final String? birthDate;
  final double? heightCm;
  final double? weightKg;

  /// 0 未知 / 1 A / 2 B / 3 AB / 4 O / 5 其他
  final int? bloodType;
  final bool isManaged;

  /// 服务端按出生日期计算的儿童标记（<14 周岁）
  final bool isChild;
  final EmergencyContact? emergencyContact;
  final String? createdAt;
  final String? updatedAt;

  String get label =>
      (relation == null || relation!.isEmpty) ? name : '$name（$relation）';

  CurrentMember toCurrentMember() =>
      CurrentMember(id: id, name: name, relation: relation);

  /// 客户端按 YYYY-MM-DD 出生日期判断是否未满 14 周岁（与服务端口径一致）。
  static bool isUnder14(String? birthDate, {DateTime? now}) {
    if (birthDate == null || birthDate.trim().isEmpty) return false;
    final parts = birthDate.trim().split('-');
    if (parts.length != 3) return false;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return false;
    final today = now ?? DateTime.now();
    var age = today.year - year;
    if (today.month < month || (today.month == month && today.day < day)) {
      age -= 1;
    }
    return age < 14;
  }

  factory Member.fromJson(Map<String, dynamic> json) {
    final contact = json['emergencyContact'];
    return Member(
      id: json['id'].toString(),
      name: json['name'] as String,
      relation: json['relation'] as String?,
      gender: (json['gender'] as num?)?.toInt() ?? 0,
      birthDate: json['birthDate'] as String?,
      heightCm: (json['heightCm'] as num?)?.toDouble(),
      weightKg: (json['weightKg'] as num?)?.toDouble(),
      bloodType: (json['bloodType'] as num?)?.toInt(),
      isManaged: json['isManaged'] == true,
      isChild: json['isChild'] == true,
      emergencyContact: contact is Map
          ? EmergencyContact.fromJson(Map<String, dynamic>.from(contact))
          : null,
      createdAt: json['createdAt'] as String?,
      updatedAt: json['updatedAt'] as String?,
    );
  }
}
