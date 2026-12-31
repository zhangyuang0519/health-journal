import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/auth/application/auth_controller.dart';

import '../../helpers/fakes.dart';

AuthController buildController({
  required FakeAuthRepository repository,
  required FakeTokenStorage tokenStorage,
  required InMemoryLocalStore localStore,
}) {
  return AuthController(
    repository: repository,
    tokenStorage: tokenStorage,
    localStore: localStore,
    autoRestore: false,
  );
}

void main() {
  group('AuthController', () {
    late FakeAuthRepository repository;
    late FakeTokenStorage tokenStorage;
    late InMemoryLocalStore localStore;
    late AuthController controller;

    setUp(() {
      repository = FakeAuthRepository();
      tokenStorage = FakeTokenStorage();
      localStore = InMemoryLocalStore();
      controller = buildController(
        repository: repository,
        tokenStorage: tokenStorage,
        localStore: localStore,
      );
    });

    tearDown(() => controller.dispose());

    test('验证码登录成功：保存令牌与用户，首次用户需要同意', () async {
      await controller.verifySmsCode(phone: '13800138000', code: '123456');

      expect(controller.state.status, AuthStatus.authenticated);
      expect(controller.state.user?.id, '1');
      expect(controller.state.needsConsent, isTrue);
      expect(tokenStorage.accessToken, 'access-1');
      expect(tokenStorage.refreshToken, 'refresh-1');
      expect(await localStore.getJson('auth.cached_user'), isNotNull);
    });

    test('acceptConsents 后无需再次同意（重启后仍免同意）', () async {
      await controller.verifySmsCode(phone: '13800138000', code: '123456');
      await controller.acceptConsents();
      expect(controller.state.needsConsent, isFalse);

      final fresh = buildController(
        repository: repository,
        tokenStorage: tokenStorage,
        localStore: localStore,
      );
      addTearDown(fresh.dispose);
      await fresh.restoreSession();
      expect(fresh.state.status, AuthStatus.authenticated);
      expect(fresh.state.user?.id, '1');
      expect(fresh.state.needsConsent, isFalse);
    });

    test('restoreSession：无令牌时进入未登录', () async {
      await controller.restoreSession();
      expect(controller.state.status, AuthStatus.unauthenticated);
    });

    test('restoreSession：有令牌+缓存用户时保持登录态，后台刷新失败不影响', () async {
      await controller.verifySmsCode(phone: '13800138000', code: '123456');

      final fresh = buildController(
        repository: repository,
        tokenStorage: tokenStorage,
        localStore: localStore,
      );
      addTearDown(fresh.dispose);
      repository.fetchMeError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );

      await fresh.restoreSession();
      expect(fresh.state.status, AuthStatus.authenticated);
      expect(fresh.state.user?.id, '1');
      await Future<void>.delayed(Duration.zero);
      expect(fresh.state.status, AuthStatus.authenticated);
    });

    test('restoreSession：无缓存且 /me 返回 401 时清理会话', () async {
      tokenStorage.accessToken = 'expired';
      tokenStorage.refreshToken = 'invalid';
      repository.fetchMeError = const ApiException(
        code: 'AUTH_UNAUTHORIZED',
        message: '未登录',
        statusCode: 401,
      );

      await controller.restoreSession();
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(tokenStorage.accessToken, isNull);
    });

    test('logout：注销 refreshToken 并清理本地会话', () async {
      await controller.verifySmsCode(phone: '13800138000', code: '123456');
      await controller.logout();

      expect(repository.revokeCalls, 1);
      expect(repository.lastRevokedToken, 'refresh-1');
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(tokenStorage.accessToken, isNull);
      expect(tokenStorage.refreshToken, isNull);
      expect(await localStore.getJson('auth.cached_user'), isNull);
    });

    test('handleSessionExpired：清空令牌并回到未登录', () async {
      await controller.verifySmsCode(phone: '13800138000', code: '123456');
      await controller.handleSessionExpired();

      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(tokenStorage.accessToken, isNull);
      expect(await localStore.getJson('auth.cached_user'), isNull);
    });
  });
}
