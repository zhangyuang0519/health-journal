import 'package:dio/dio.dart';

import '../storage/token_storage.dart';
import 'api_envelope.dart';
import 'api_exception.dart';

/// 刷新令牌（服务端对 refreshToken 做轮换：旧 refreshToken 立即作废）。
abstract class TokenRefresher {
  /// 成功返回新的 accessToken；refreshToken 已失效返回 null（并清空本地令牌）。
  /// 网络异常时抛出 [DioException]，调用方应保留登录态。
  Future<String?> refreshAccessToken();
}

class HttpTokenRefresher implements TokenRefresher {
  HttpTokenRefresher({
    required this.authDio,
    required this.tokenStorage,
  });

  final Dio authDio;
  final TokenStorage tokenStorage;

  /// 并发刷新合并：多个请求同时 401 时只发一次 /auth/refresh。
  Future<String?>? _inFlight;

  @override
  Future<String?> refreshAccessToken() {
    final inFlight = _inFlight;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _doRefresh().whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<String?> _doRefresh() async {
    final refreshToken = await tokenStorage.readRefreshToken();
    if (refreshToken == null || refreshToken.isEmpty) {
      return null;
    }
    try {
      final response = await authDio.post<Object?>(
        '/auth/refresh',
        data: {'refreshToken': refreshToken},
      );
      final data = apiDataMap(response.data);
      final accessToken = data['accessToken'];
      final newRefreshToken = data['refreshToken'];
      if (accessToken is! String || newRefreshToken is! String) {
        await tokenStorage.clearTokens();
        return null;
      }
      await tokenStorage.saveTokens(
        accessToken: accessToken,
        refreshToken: newRefreshToken,
      );
      return accessToken;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 400 || status == 401) {
        // refreshToken 失效（已轮换/过期/被撤销）
        await tokenStorage.clearTokens();
        return null;
      }
      rethrow;
    } on ApiException {
      await tokenStorage.clearTokens();
      return null;
    }
  }
}
