import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/token_refresher.dart';

import '../../helpers/fakes.dart';

void main() {
  group('HttpTokenRefresher', () {
    test('没有 refreshToken 时返回 null 且不发请求', () async {
      final storage = FakeTokenStorage();
      var calls = 0;
      final dio = createDioWithAdapter((options, body) {
        calls++;
        return jsonResponse(200, {'code': 'OK', 'data': const {}});
      });
      final refresher = HttpTokenRefresher(authDio: dio, tokenStorage: storage);

      final result = await refresher.refreshAccessToken();
      expect(result, isNull);
      expect(calls, 0);
    });

    test('刷新成功返回新 accessToken 并保存轮换后的令牌', () async {
      final storage = FakeTokenStorage(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      );
      final dio = createDioWithAdapter((options, body) {
        expect(options.path, '/auth/refresh');
        expect(jsonDecode(body!)['refreshToken'], 'old-refresh');
        return jsonResponse(200, {
          'code': 'OK',
          'data': {
            'accessToken': 'new-access',
            'refreshToken': 'new-refresh',
            'tokenType': 'Bearer',
            'expiresIn': 7200,
          },
        });
      });
      final refresher = HttpTokenRefresher(authDio: dio, tokenStorage: storage);

      final result = await refresher.refreshAccessToken();
      expect(result, 'new-access');
      expect(storage.accessToken, 'new-access');
      expect(storage.refreshToken, 'new-refresh');
    });

    test('并发调用只发起一次刷新请求', () async {
      final storage = FakeTokenStorage(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      );
      var calls = 0;
      final dio = createDioWithAdapter((options, body) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return jsonResponse(200, {
          'code': 'OK',
          'data': {
            'accessToken': 'new-access',
            'refreshToken': 'new-refresh',
            'tokenType': 'Bearer',
            'expiresIn': 7200,
          },
        });
      });
      final refresher = HttpTokenRefresher(authDio: dio, tokenStorage: storage);

      final results = await Future.wait([
        refresher.refreshAccessToken(),
        refresher.refreshAccessToken(),
        refresher.refreshAccessToken(),
      ]);
      expect(results, ['new-access', 'new-access', 'new-access']);
      expect(calls, 1);
    });

    test('refreshToken 失效（401）时清空令牌并返回 null', () async {
      final storage = FakeTokenStorage(
        accessToken: 'old-access',
        refreshToken: 'invalid-refresh',
      );
      final dio = createDioWithAdapter((options, body) {
        return jsonResponse(401, {
          'code': 'AUTH_REFRESH_INVALID',
          'message': '登录已失效，请重新登录',
          'statusCode': 401,
        });
      });
      final refresher = HttpTokenRefresher(authDio: dio, tokenStorage: storage);

      final result = await refresher.refreshAccessToken();
      expect(result, isNull);
      expect(storage.accessToken, isNull);
      expect(storage.refreshToken, isNull);
    });

    test('刷新时网络异常抛出错误并保留本地令牌', () async {
      final storage = FakeTokenStorage(
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
      );
      final dio = createDioWithAdapter((options, body) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });
      final refresher = HttpTokenRefresher(authDio: dio, tokenStorage: storage);

      await expectLater(
        refresher.refreshAccessToken(),
        throwsA(isA<DioException>()),
      );
      expect(storage.accessToken, 'old-access');
      expect(storage.refreshToken, 'old-refresh');
    });
  });
}
