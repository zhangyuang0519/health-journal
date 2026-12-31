/// 当前成员的轻量模型（完整的成员档案与接口在步骤 9 接入）。
class CurrentMember {
  const CurrentMember({
    required this.id,
    required this.name,
    this.relation,
  });

  final String id;
  final String name;
  final String? relation;

  String get label =>
      (relation == null || relation!.isEmpty) ? name : '$name（$relation）';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (relation != null) 'relation': relation,
      };

  factory CurrentMember.fromJson(Map<String, dynamic> json) => CurrentMember(
        id: json['id'].toString(),
        name: json['name'] as String,
        relation: json['relation'] as String?,
      );
}
