/// 家庭管理领域模型（步骤 20）：家庭信息、账号列表与角色。
class FamilyRoles {
  const FamilyRoles._();

  static const int owner = 1;
  static const int manager = 2;

  static String label(int role) => role == owner ? '所有者' : '管理者';
}

class FamilyInfo {
  const FamilyInfo({
    required this.id,
    required this.name,
    required this.myRole,
    this.inviteCode,
    this.inviteCodeExpiresAt,
    this.dissolveRequestedAt,
    this.dissolveScheduledAt,
    required this.userCount,
    required this.memberCount,
    this.maxUsers = 5,
    this.maxMembers = 8,
    this.createdAt,
  });

  final String id;
  final String name;
  final int myRole;
  final String? inviteCode;
  final String? inviteCodeExpiresAt;
  final String? dissolveRequestedAt;
  final String? dissolveScheduledAt;
  final int userCount;
  final int memberCount;
  final int maxUsers;
  final int maxMembers;
  final String? createdAt;

  bool get isOwner => myRole == FamilyRoles.owner;
  bool get hasPendingDissolve =>
      dissolveRequestedAt != null && dissolveRequestedAt!.isNotEmpty;
  String get myRoleLabel => FamilyRoles.label(myRole);

  factory FamilyInfo.fromJson(Map<String, dynamic> json) => FamilyInfo(
        id: json['id'].toString(),
        name: json['name'] as String? ?? '我的家庭',
        myRole: (json['myRole'] as num?)?.toInt() ?? FamilyRoles.manager,
        inviteCode: json['inviteCode'] as String?,
        inviteCodeExpiresAt: json['inviteCodeExpiresAt'] as String?,
        dissolveRequestedAt: json['dissolveRequestedAt'] as String?,
        dissolveScheduledAt: json['dissolveScheduledAt'] as String?,
        userCount: (json['userCount'] as num?)?.toInt() ?? 0,
        memberCount: (json['memberCount'] as num?)?.toInt() ?? 0,
        maxUsers: (json['maxUsers'] as num?)?.toInt() ?? 5,
        maxMembers: (json['maxMembers'] as num?)?.toInt() ?? 8,
        createdAt: json['createdAt'] as String?,
      );
}

class FamilyUser {
  const FamilyUser({
    required this.userId,
    this.nickname,
    this.phoneMasked,
    required this.role,
    required this.isSelf,
    this.joinedAt,
  });

  final String userId;
  final String? nickname;
  final String? phoneMasked;
  final int role;
  final bool isSelf;
  final String? joinedAt;

  bool get isOwner => role == FamilyRoles.owner;
  String get roleLabel => FamilyRoles.label(role);
  String get displayName {
    final name = nickname?.trim() ?? '';
    return name.isEmpty ? '用户$userId' : name;
  }

  factory FamilyUser.fromJson(Map<String, dynamic> json) => FamilyUser(
        userId: json['userId'].toString(),
        nickname: json['nickname'] as String?,
        phoneMasked: json['phoneMasked'] as String?,
        role: (json['role'] as num?)?.toInt() ?? FamilyRoles.manager,
        isSelf: json['isSelf'] == true,
        joinedAt: json['joinedAt'] as String?,
      );
}
