import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/auth_interceptor.dart';

import '../../helpers/fakes.dart';

void main() {
  group('AuthInterceptor（Token 自动刷新）', () {
    test('请求自动附带 Authorization: Bearer <accessToken>', () async {
      final storage = FakeTokenStorage(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      );
      String? capturedAuthorization;
      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async {},
        handler: (options, body) {
          capturedAuthorization = options.headers['Authorization'] as String?;
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'id': '1', 'nickname': '张三'},
          });
        },
      );

      final response = await client.dio.get<Object?>('/me');
      expect(response.statusCode, 200);
      expect(capturedAuthorization, 'Bearer access-1');
    });

    test('401 时刷新令牌并重试原请求，保存新令牌', () async {
      final storage = FakeTokenStorage(
        accessToken: 'expired-access',
        refreshToken: 'refresh-1',
      );
      var refreshCalls = 0;
      var sessionExpiredCalls = 0;

      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async => sessionExpiredCalls++,
        handler: (options, body) {
          if (options.path == '/auth/refresh') {
            refreshCalls++;
            expect(jsonDecode(body!)['refreshToken'], 'refresh-1');
            return jsonResponse(200, {
              'code': 'OK',
              'data': {
                'accessToken': 'fresh-access',
                'refreshToken': 'refresh-2',
                'tokenType': 'Bearer',
                'expiresIn': 7200,
              },
            });
          }
          if (options.headers['Authorization'] != 'Bearer fresh-access') {
            return jsonResponse(401, {
              'code': 'AUTH_UNAUTHORIZED',
              'message': '未登录',
              'statusCode': 401,
            });
          }
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'id': '1', 'nickname': '张三'},
          });
        },
      );

      final response = await client.dio.get<Object?>('/me');
      expect(response.statusCode, 200);
      expect(refreshCalls, 1);
      expect(sessionExpiredCalls, 0);
      expect(storage.accessToken, 'fresh-access');
      expect(storage.refreshToken, 'refresh-2');
    });

    test('刷新令牌失效：清空本地令牌并触发会话过期回调', () async {
      final storage = FakeTokenStorage(
        accessToken: 'expired-access',
        refreshToken: 'invalid-refresh',
      );
      var sessionExpiredCalls = 0;

      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async => sessionExpiredCalls++,
        handler: (options, body) {
          if (options.path == '/auth/refresh') {
            return jsonResponse(401, {
              'code': 'AUTH_REFRESH_INVALID',
              'message': '登录已失效，请重新登录',
              'statusCode': 401,
            });
          }
          return jsonResponse(401, {
            'code': 'AUTH_UNAUTHORIZED',
            'message': '未登录',
            'statusCode': 401,
          });
        },
      );

      await expectLater(
        client.dio.get<Object?>('/me'),
        throwsA(isA<DioException>()),
      );
      expect(sessionExpiredCalls, 1);
      expect(storage.accessToken, isNull);
      expect(storage.refreshToken, isNull);
    });

    test('并发 401 只发起一次刷新，两个请求都成功重试', () async {
      final storage = FakeTokenStorage(
        accessToken: 'expired-access',
        refreshToken: 'refresh-1',
      );
      var refreshCalls = 0;

      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async {},
        handler: (options, body) async {
          if (options.path == '/auth/refresh') {
            refreshCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return jsonResponse(200, {
              'code': 'OK',
              'data': {
                'accessToken': 'fresh-access',
                'refreshToken': 'refresh-2',
                'tokenType': 'Bearer',
                'expiresIn': 7200,
              },
            });
          }
          if (options.headers['Authorization'] != 'Bearer fresh-access') {
            return jsonResponse(401, {
              'code': 'AUTH_UNAUTHORIZED',
              'message': '未登录',
              'statusCode': 401,
            });
          }
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'path': options.path},
          });
        },
      );

      final responses = await Future.wait([
        client.dio.get<Object?>('/a'),
        client.dio.get<Object?>('/b'),
      ]);
      expect(responses.every((response) => response.statusCode == 200), true);
      expect(refreshCalls, 1);
      expect(storage.accessToken, 'fresh-access');
    });

    test('重试后仍 401 时不循环刷新', () async {
      final storage = FakeTokenStorage(
        accessToken: 'expired-access',
        refreshToken: 'refresh-1',
      );
      var refreshCalls = 0;

      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async {},
        handler: (options, body) {
          if (options.path == '/auth/refresh') {
            refreshCalls++;
            return jsonResponse(200, {
              'code': 'OK',
              'data': {
                'accessToken': 'still-invalid',
                'refreshToken': 'refresh-2',
                'tokenType': 'Bearer',
                'expiresIn': 7200,
              },
            });
          }
          return jsonResponse(401, {
            'code': 'AUTH_UNAUTHORIZED',
            'message': '未登录',
            'statusCode': 401,
          });
        },
      );

      await expectLater(
        client.dio.get<Object?>('/me'),
        throwsA(isA<DioException>()),
      );
      expect(refreshCalls, 1);
    });

    test('skipAuth 请求不附带令牌', () async {
      final storage = FakeTokenStorage(accessToken: 'access-1');
      String? capturedAuthorization;
      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async {},
        handler: (options, body) {
          capturedAuthorization = options.headers['Authorization'] as String?;
          return jsonResponse(200, {'code': 'OK', 'data': const {}});
        },
      );

      await client.dio.get<Object?>(
        '/public',
        options: Options(extra: {AuthInterceptor.skipAuthKey: true}),
      );
      expect(capturedAuthorization, isNull);
    });
  });
}
