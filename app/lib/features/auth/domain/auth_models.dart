class AppUser {
  const AppUser({
    required this.id,
    this.nickname,
    this.avatarUrl,
    this.createdAt,
    this.currentMemberId,
  });

  final String id;
  final String? nickname;
  final String? avatarUrl;
  final String? createdAt;

  /// 服务端保存的当前成员 id（每个账号各自维护，可为空）。
  final String? currentMemberId;

  String get displayName =>
      (nickname != null && nickname!.isNotEmpty) ? nickname! : '家人';

  AppUser withCurrentMemberId(String? memberId) => AppUser(
        id: id,
        nickname: nickname,
        avatarUrl: avatarUrl,
        createdAt: createdAt,
        currentMemberId: memberId,
      );

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'].toString(),
        nickname: json['nickname'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        createdAt: json['createdAt'] as String?,
        currentMemberId: json['currentMemberId']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nickname': nickname,
        'avatarUrl': avatarUrl,
        'createdAt': createdAt,
        'currentMemberId': currentMemberId,
      };
}

class AuthTokens {
  const AuthTokens({
    required this.accessToken,
    required this.refreshToken,
    this.tokenType = 'Bearer',
    this.expiresIn = 7200,
  });

  final String accessToken;
  final String refreshToken;
  final String tokenType;
  final int expiresIn;

  factory AuthTokens.fromJson(Map<String, dynamic> json) {
    final accessToken = json['accessToken'];
    final refreshToken = json['refreshToken'];
    if (accessToken is! String || refreshToken is! String) {
      throw const FormatException('令牌响应缺少字段');
    }
    return AuthTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: json['tokenType'] as String? ?? 'Bearer',
      expiresIn: (json['expiresIn'] as num?)?.toInt() ?? 7200,
    );
  }
}

class LoginResult {
  const LoginResult({
    required this.tokens,
    required this.user,
    required this.isNewUser,
  });

  final AuthTokens tokens;
  final AppUser user;
  final bool isNewUser;

  factory LoginResult.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    if (user is! Map) {
      throw const FormatException('登录响应缺少用户信息');
    }
    return LoginResult(
      tokens: AuthTokens.fromJson(json),
      user: AppUser.fromJson(Map<String, dynamic>.from(user)),
      isNewUser: json['isNewUser'] == true,
    );
  }
}

class SendSmsResult {
  const SendSmsResult({
    required this.sent,
    required this.cooldownSeconds,
    this.devCode,
  });

  final bool sent;
  final int cooldownSeconds;

  /// 仅开发环境（mock 短信）返回，方便本地联调。
  final String? devCode;

  factory SendSmsResult.fromJson(Map<String, dynamic> json) => SendSmsResult(
        sent: json['sent'] == true,
        cooldownSeconds: (json['cooldownSeconds'] as num?)?.toInt() ?? 60,
        devCode: json['devCode'] as String?,
      );
}
