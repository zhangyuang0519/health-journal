import '../../../core/current_member/current_member.dart';

/// 健康成员（步骤 9 基础字段：称呼、称谓、性别、代管标记）。
/// 完整档案字段与健康档案项在步骤 10 扩展。
class Member {
  const Member({
    required this.id,
    required this.name,
    this.relation,
    this.gender = 0,
    this.isManaged = false,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? relation;

  /// 0 未知 / 1 男 / 2 女
  final int gender;
  final bool isManaged;
  final String? createdAt;
  final String? updatedAt;

  String get label =>
      (relation == null || relation!.isEmpty) ? name : '$name（$relation）';

  CurrentMember toCurrentMember() =>
      CurrentMember(id: id, name: name, relation: relation);

  factory Member.fromJson(Map<String, dynamic> json) => Member(
        id: json['id'].toString(),
        name: json['name'] as String,
        relation: json['relation'] as String?,
        gender: (json['gender'] as num?)?.toInt() ?? 0,
        isManaged: json['isManaged'] == true,
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}
