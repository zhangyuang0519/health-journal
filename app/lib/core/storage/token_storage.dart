/// 令牌存储抽象：实现必须使用系统安全存储（Android Keystore / iOS Keychain），
/// 不得使用普通本地存储（SharedPreferences / Hive 等）。
abstract class TokenStorage {
  Future<String?> readAccessToken();

  Future<String?> readRefreshToken();

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  });

  Future<void> clearTokens();
}
