import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/auth_controller.dart';
import '../config/app_config.dart';
import '../storage/storage_providers.dart';
import '../storage/token_storage.dart';
import 'auth_interceptor.dart';
import 'token_refresher.dart';

/// 网络客户端：
/// - [authDio]：不自动附带 Token、不触发刷新，用于 /auth/* 公开接口与刷新令牌
/// - [dio]：自动附带 Access Token，401 时刷新令牌并重试原请求
class ApiClient {
  ApiClient({
    required String baseUrl,
    required TokenStorage tokenStorage,
    required Future<void> Function() onSessionExpired,
  }) {
    final options = BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 20),
      headers: const {'Content-Type': 'application/json'},
    );
    authDio = Dio(options);
    final authedDio = Dio(options);
    authedDio.interceptors.add(
      AuthInterceptor(
        tokenStorage: tokenStorage,
        tokenRefresher: HttpTokenRefresher(
          authDio: authDio,
          tokenStorage: tokenStorage,
        ),
        onSessionExpired: onSessionExpired,
        retryRequest: (requestOptions) =>
            authedDio.fetch<dynamic>(requestOptions),
      ),
    );
    dio = authedDio;
  }

  late final Dio authDio;
  late final Dio dio;
}

final Provider<ApiClient> apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(appConfigProvider);
  final tokenStorage = ref.watch(tokenStorageProvider);
  return ApiClient(
    baseUrl: config.apiBaseUrl,
    tokenStorage: tokenStorage,
    onSessionExpired: () =>
        ref.read(authControllerProvider.notifier).handleSessionExpired(),
  );
});
