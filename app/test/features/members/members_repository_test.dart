import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/members/data/members_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('MembersRepository', () {
    test('fetchMembers 解析成员列表', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/members');
          return jsonResponse(200, {
            'code': 'OK',
            'data': [
              {
                'id': '1',
                'name': '王奶奶',
                'relation': '奶奶',
                'gender': 2,
                'isManaged': false,
              },
              {
                'id': '2',
                'name': '小明',
                'relation': null,
                'gender': 1,
                'isManaged': true,
              },
            ],
          });
        },
      );
      final repository = MembersRepository(apiClient: client);

      final members = await repository.fetchMembers();

      expect(members, hasLength(2));
      expect(members[0].id, '1');
      expect(members[0].label, '王奶奶（奶奶）');
      expect(members[1].label, '小明');
      expect(members[1].isManaged, isTrue);
    });

    test('createMember 提交称呼与称谓并解析返回成员', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/members');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request, {'name': '王奶奶', 'relation': '奶奶'});
          return jsonResponse(201, {
            'code': 'OK',
            'data': {'id': '5', 'name': '王奶奶', 'relation': '奶奶'},
          });
        },
      );
      final repository = MembersRepository(apiClient: client);

      final member = await repository.createMember(
        name: '王奶奶',
        relation: '奶奶',
      );

      expect(member.id, '5');
      expect(member.label, '王奶奶（奶奶）');
    });

    test('updateMember 与 deleteMember 使用正确路径和方法', () async {
      final requests = <String>[];
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          requests.add('${options.method} ${options.path}');
          if (options.method == 'PUT') {
            final request = jsonDecode(body!) as Map<String, dynamic>;
            expect(request['name'], '王阿姨');
            expect(request['relation'], '妈妈');
            expect(request['gender'], 0);
            expect(request.containsKey('birthDate'), isTrue);
            expect(request['birthDate'], isNull);
            expect(request['emergencyContact'], isNull);
            return jsonResponse(200, {
              'code': 'OK',
              'data': {'id': '5', 'name': '王阿姨', 'relation': '妈妈'},
            });
          }
          expect(options.method, 'DELETE');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'deleted': true},
          });
        },
      );
      final repository = MembersRepository(apiClient: client);

      final updated = await repository.updateMember(
        id: '5',
        name: '王阿姨',
        relation: '妈妈',
      );
      expect(updated.name, '王阿姨');
      await repository.deleteMember('5');

      expect(requests, ['PUT /members/5', 'DELETE /members/5']);
    });

    test('setCurrentMember 调 PUT /me/current-member', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'PUT');
          expect(options.path, '/me/current-member');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request, {'memberId': '2'});
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'currentMemberId': '2'},
          });
        },
      );
      final repository = MembersRepository(apiClient: client);

      await repository.setCurrentMember('2');
    });

    test('越权 403 映射为带 code 的 ApiException', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          return jsonResponse(403, {
            'code': 'FAMILY_FORBIDDEN',
            'message': '无权访问该成员',
            'statusCode': 403,
          });
        },
      );
      final repository = MembersRepository(apiClient: client);

      await expectLater(
        repository.fetchMembers(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'FAMILY_FORBIDDEN')
              .having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });
  });
}
