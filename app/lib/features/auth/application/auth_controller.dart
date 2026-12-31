import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/storage/local_store.dart';
import '../../../core/storage/storage_providers.dart';
import '../../../core/storage/token_storage.dart';
import '../data/auth_repository.dart';
import '../domain/auth_models.dart';
import 'consent_versions.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    required this.status,
    this.user,
    this.needsConsent = false,
  });

  const AuthState.unknown() : this(status: AuthStatus.unknown);

  const AuthState.unauthenticated() : this(status: AuthStatus.unauthenticated);

  final AuthStatus status;
  final AppUser? user;

  /// 是否还需要完成首次同意（隐私政策 + 敏感健康信息单独同意）。
  final bool needsConsent;

  bool get isAuthenticated => status == AuthStatus.authenticated;
}

class AuthController extends StateNotifier<AuthState> {
  AuthController({
    required this.repository,
    required this.tokenStorage,
    required this.localStore,
    bool autoRestore = true,
  }) : super(const AuthState.unknown()) {
    if (autoRestore) {
      unawaited(restoreSession());
    }
  }

  final AuthRepository repository;
  final TokenStorage tokenStorage;
  final LocalStore localStore;

  static const String _cachedUserKey = 'auth.cached_user';
  static const String _privacyConsentType = 'privacy';
  static const String _sensitiveConsentType = 'sensitive_health';

  static String _consentKey(String userId, String type) =>
      'consent:$userId:$type';

  /// 应用启动时恢复登录态：本地有令牌则视为已登录（离线也能保持登录态），
  /// 并在后台刷新 /me；令牌完全失效（401 + 刷新失败）时退回未登录。
  Future<void> restoreSession() async {
    final accessToken = await tokenStorage.readAccessToken();
    if (accessToken == null || accessToken.isEmpty) {
      if (mounted) {
        state = const AuthState.unauthenticated();
      }
      return;
    }

    final cached = await localStore.getJson(_cachedUserKey);
    if (cached != null) {
      try {
        final user = AppUser.fromJson(cached);
        await _setAuthenticated(user);
        unawaited(_refreshProfile());
        return;
      } catch (_) {
        // 缓存损坏，回退为请求 /me
      }
    }

    try {
      final user = await repository.fetchMe();
      await _setAuthenticated(user);
    } catch (_) {
      await _clearSession();
    }
  }

  Future<void> _refreshProfile() async {
    try {
      final user = await repository.fetchMe();
      // 拉取期间用户可能已退出登录，此时不再回写登录态
      if (!mounted || !state.isAuthenticated) {
        return;
      }
      await _setAuthenticated(user);
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await handleSessionExpired();
      }
      // 其他错误（如网络异常）保持本地登录态，不打断使用
    } catch (_) {
      // 网络异常：保持本地登录态
    }
  }

  Future<SendSmsResult> sendSmsCode(String phone) =>
      repository.sendSmsCode(phone);

  Future<void> verifySmsCode({
    required String phone,
    required String code,
  }) async {
    final result = await repository.verifySmsCode(phone: phone, code: code);
    await tokenStorage.saveTokens(
      accessToken: result.tokens.accessToken,
      refreshToken: result.tokens.refreshToken,
    );
    await _setAuthenticated(result.user);
  }

  /// 保存两层同意：隐私政策 + 敏感健康信息单独同意。
  /// TODO(步骤 9+): 后端 `POST /me/consents` 就绪后同步写入 user_consents 表。
  Future<void> acceptConsents() async {
    final user = state.user;
    if (user == null) {
      return;
    }
    final now = DateTime.now().toUtc().toIso8601String();
    await localStore.setJson(_consentKey(user.id, _privacyConsentType), {
      'version': ConsentVersions.privacy,
      'acceptedAt': now,
    });
    await localStore.setJson(_consentKey(user.id, _sensitiveConsentType), {
      'version': ConsentVersions.sensitiveHealth,
      'acceptedAt': now,
    });
    if (!mounted) {
      return;
    }
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      needsConsent: false,
    );
  }

  Future<void> logout() async {
    final refreshToken = await tokenStorage.readRefreshToken();
    if (refreshToken != null && refreshToken.isNotEmpty) {
      try {
        await repository.revokeRefreshToken(refreshToken);
      } catch (_) {
        // 服务端注销失败不阻塞本地登出
      }
    }
    await _clearSession();
  }

  /// 切换当前成员后同步本地缓存中的 currentMemberId（服务端已由成员接口保存）。
  void setLocalCurrentMemberId(String? memberId) {
    final current = state.user;
    if (current == null || current.currentMemberId == memberId) {
      return;
    }
    final updated = current.withCurrentMemberId(memberId);
    state = AuthState(
      status: state.status,
      user: updated,
      needsConsent: state.needsConsent,
    );
    unawaited(localStore.setJson(_cachedUserKey, updated.toJson()));
  }

  /// 刷新令牌失效（或服务端返回 401 且无法刷新）时清理会话。
  Future<void> handleSessionExpired() async {
    await _clearSession();
  }

  Future<void> _setAuthenticated(AppUser user) async {
    await localStore.setJson(_cachedUserKey, user.toJson());
    final needsConsent = !(await _hasRequiredConsents(user.id));
    if (!mounted) {
      return;
    }
    state = AuthState(
      status: AuthStatus.authenticated,
      user: user,
      needsConsent: needsConsent,
    );
  }

  Future<void> _clearSession() async {
    await tokenStorage.clearTokens();
    await localStore.remove(_cachedUserKey);
    if (mounted) {
      state = const AuthState.unauthenticated();
    }
  }

  Future<bool> _hasRequiredConsents(String userId) async {
    final privacy = await localStore.getJson(
      _consentKey(userId, _privacyConsentType),
    );
    final sensitive = await localStore.getJson(
      _consentKey(userId, _sensitiveConsentType),
    );
    return privacy?['version'] == ConsentVersions.privacy &&
        sensitive?['version'] == ConsentVersions.sensitiveHealth;
  }
}

final StateNotifierProvider<AuthController, AuthState> authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(
    repository: ref.watch(authRepositoryProvider),
    tokenStorage: ref.watch(tokenStorageProvider),
    localStore: ref.watch(localStoreProvider),
  );
});
