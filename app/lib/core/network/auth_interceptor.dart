import 'package:dio/dio.dart';

import '../storage/token_storage.dart';
import 'token_refresher.dart';

/// 给请求自动附带 Access Token；遇到 401 时用 Refresh Token 换新令牌并重试一次原请求。
class AuthInterceptor extends Interceptor {
  AuthInterceptor({
    required this.tokenStorage,
    required this.tokenRefresher,
    required this.onSessionExpired,
    required this.retryRequest,
  });

  /// 请求 extra 里带 `skipAuth: true` 时不附带令牌、不触发刷新（登录/刷新等公开接口）。
  static const String skipAuthKey = 'skipAuth';
  static const String _retriedKey = 'authRetried';

  final TokenStorage tokenStorage;
  final TokenRefresher tokenRefresher;
  final Future<void> Function() onSessionExpired;
  final Future<Response<dynamic>> Function(RequestOptions options) retryRequest;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra[skipAuthKey] != true) {
      final token = await tokenStorage.readAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    final isUnauthorized = err.response?.statusCode == 401;
    final shouldTryRefresh = isUnauthorized &&
        request.extra[skipAuthKey] != true &&
        request.extra[_retriedKey] != true;

    if (!shouldTryRefresh) {
      handler.next(err);
      return;
    }

    String? newAccessToken;
    try {
      newAccessToken = await tokenRefresher.refreshAccessToken();
    } catch (_) {
      // 刷新时网络异常：保留登录态，把原始错误交给上层
      handler.next(err);
      return;
    }

    if (newAccessToken == null) {
      await onSessionExpired();
      handler.next(err);
      return;
    }

    request.extra[_retriedKey] = true;
    request.headers['Authorization'] = 'Bearer $newAccessToken';
    try {
      final response = await retryRequest(request);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}
