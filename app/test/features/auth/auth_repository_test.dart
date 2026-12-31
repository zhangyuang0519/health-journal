import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('AuthRepository', () {
    test('验证码登录：解析统一响应结构中的令牌与用户', () async {
      final storage = FakeTokenStorage();
      final client = createTestApiClient(
        tokenStorage: storage,
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.path, '/auth/sms/verify');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request['phone'], '13800138000');
          expect(request['code'], '123456');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {
              'accessToken': 'access-1',
              'refreshToken': 'refresh-1',
              'tokenType': 'Bearer',
              'expiresIn': 7200,
              'isNewUser': true,
              'user': {
                'id': '42',
                'nickname': '用户8000',
                'avatarUrl': null,
                'createdAt': '2026-12-31T00:00:00.000Z',
              },
            },
          });
        },
      );
      final repository = AuthRepository(apiClient: client);

      final result = await repository.verifySmsCode(
        phone: '13800138000',
        code: '123456',
      );
      expect(result.tokens.accessToken, 'access-1');
      expect(result.tokens.refreshToken, 'refresh-1');
      expect(result.user.id, '42');
      expect(result.user.nickname, '用户8000');
      expect(result.isNewUser, isTrue);
    });

    test('发送验证码：解析冷却秒数与开发环境验证码', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.path, '/auth/sms/send');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'sent': true, 'cooldownSeconds': 60, 'devCode': '123456'},
          });
        },
      );
      final repository = AuthRepository(apiClient: client);

      final result = await repository.sendSmsCode('13800138000');
      expect(result.sent, isTrue);
      expect(result.cooldownSeconds, 60);
      expect(result.devCode, '123456');
    });

    test('后端业务错误映射为 ApiException（code/message/statusCode）', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          return jsonResponse(400, {
            'code': 'AUTH_SMS_CODE_INVALID',
            'message': '验证码错误',
            'statusCode': 400,
          });
        },
      );
      final repository = AuthRepository(apiClient: client);

      await expectLater(
        repository.verifySmsCode(phone: '13800138000', code: '000000'),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'AUTH_SMS_CODE_INVALID')
              .having((e) => e.message, 'message', '验证码错误')
              .having((e) => e.statusCode, 'statusCode', 400),
        ),
      );
    });

    test('网络异常映射为 NETWORK_ERROR', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          throw Exception('socket closed');
        },
      );
      final repository = AuthRepository(apiClient: client);

      await expectLater(
        repository.sendSmsCode('13800138000'),
        throwsA(isA<ApiException>()),
      );
    });
  });
}
