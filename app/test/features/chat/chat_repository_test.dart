import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/chat/data/chat_repository.dart';
import 'package:health_journal/features/chat/data/sse_parser.dart';
import 'package:health_journal/features/chat/domain/chat_stream_event.dart';

import '../../helpers/fakes.dart';

ResponseBody _streamResponse(
  List<List<int>> chunks, {
  int status = 200,
  String contentType = 'text/event-stream; charset=utf-8',
}) {
  return ResponseBody(
    Stream<Uint8List>.fromIterable(
      chunks.map((chunk) => Uint8List.fromList(chunk)),
    ),
    status,
    headers: {
      'content-type': [contentType],
    },
  );
}

void main() {
  group('ChatRepository', () {
    test('fetchConversations / createConversation / delete / fetchMessages 路径与参数正确',
        () async {
      final calls = <String>[];
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          calls.add('${options.method} ${options.path}');
          if (options.method == 'GET' && options.path == '/conversations') {
            expect(options.queryParameters['member_id'], '1');
            return jsonResponse(200, {
              'code': 'OK',
              'data': [
                {
                  'id': '10',
                  'memberId': '1',
                  'title': '最近血压',
                  'lastMessageAt': '2026-12-31T05:00:00.000Z',
                  'createdAt': '2026-12-31T04:00:00.000Z',
                  'updatedAt': '2026-12-31T05:00:00.000Z',
                },
              ],
            });
          }
          if (options.method == 'POST' && options.path == '/conversations') {
            final request = jsonDecode(body!) as Map<String, dynamic>;
            expect(request, {'member_id': '1', 'title': '新会话'});
            return jsonResponse(201, {
              'code': 'OK',
              'data': {
                'id': '11',
                'memberId': '1',
                'title': '新会话',
                'createdAt': '2026-12-31T04:00:00.000Z',
                'updatedAt': '2026-12-31T04:00:00.000Z',
              },
            });
          }
          if (options.method == 'GET' &&
              options.path == '/conversations/10/messages') {
            return jsonResponse(200, {
              'code': 'OK',
              'data': [
                {
                  'id': '101',
                  'role': 1,
                  'content': '今天头疼',
                  'intent': 7,
                  'isOffTopic': false,
                  'redFlagHit': false,
                  'createdAt': '2026-12-31T05:00:00.000Z',
                },
                {
                  'id': '102',
                  'role': 2,
                  'content': '建议先休息',
                  'model': 'qwen-plus-test',
                  'promptTokens': 20,
                  'completionTokens': 5,
                  'latencyMs': 1200,
                  'quickReplies': ['血压高平时吃什么要注意？'],
                  'createdAt': '2026-12-31T05:01:00.000Z',
                },
              ],
            });
          }
          if (options.method == 'DELETE' &&
              options.path == '/conversations/10') {
            return jsonResponse(200, {
              'code': 'OK',
              'data': {'deleted': true},
            });
          }
          return jsonResponse(404, {'code': 'NOT_FOUND', 'message': 'not found'});
        },
      );
      final repository = ChatRepository(apiClient: client);

      final conversations = await repository.fetchConversations('1');
      expect(conversations.single.displayTitle, '最近血压');
      expect(conversations.single.memberId, '1');

      final created = await repository.createConversation('1', title: '新会话');
      expect(created.id, '11');

      final messages = await repository.fetchMessages('10');
      expect(messages, hasLength(2));
      expect(messages[0].isUser, isTrue);
      expect(messages[1].isAssistant, isTrue);
      expect(messages[1].model, 'qwen-plus-test');
      expect(messages[1].promptTokens, 20);
      expect(messages[1].quickReplies, ['血压高平时吃什么要注意？']);
      expect(messages[0].quickReplies, isEmpty);

      await repository.deleteConversation('10');

      expect(calls, [
        'GET /conversations',
        'POST /conversations',
        'GET /conversations/10/messages',
        'DELETE /conversations/10',
      ]);
    });

    test('streamMessage 解析跨 chunk / 跨中文字节的 SSE 事件', () async {
      final now = '2026-12-31T05:00:00.000Z';
      final sse = [
        'event: delta\ndata: {"content":"建议先"}\n\n',
        'event: delta\ndata: {"content":"休息观察。"}\n\n',
        'event: done\ndata: ${jsonEncode({
          'userMessage': {
            'id': '101',
            'role': 1,
            'content': '今天头疼',
            'createdAt': now,
          },
          'assistantMessage': {
            'id': '102',
            'role': 2,
            'content': '建议先休息观察。',
            'model': 'qwen-plus-test',
            'promptTokens': 20,
            'completionTokens': 4,
            'latencyMs': 800,
            'createdAt': now,
          },
          'conversation': {
            'id': '10',
            'memberId': '1',
            'title': '今天头疼',
            'lastMessageAt': now,
            'createdAt': now,
            'updatedAt': now,
          },
        })}\n\n',
      ].join();
      final bytes = utf8.encode(sse);
      // 切在中文 UTF-8 字节中间和事件边界中间
      final cut1 = sse.indexOf('建议先') + 1;
      final cut2 = sse.indexOf('event: done') + 5;
      final chunks = [
        bytes.sublist(0, cut1 < 0 ? 10 : sse.substring(0, sse.indexOf('建议先')).length + 1),
        bytes.sublist(
          sse.substring(0, sse.indexOf('建议先')).length + 1,
          sse.substring(0, sse.indexOf('event: done')).length + 5,
        ),
        bytes.sublist(
          sse.substring(0, sse.indexOf('event: done')).length + 5,
        ),
      ];
      expect(cut2, greaterThan(0));

      late RequestOptions capturedOptions;
      late String capturedBody;
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          capturedOptions = options;
          capturedBody = body ?? '';
          return _streamResponse(chunks);
        },
      );
      final repository = ChatRepository(apiClient: client);

      final events = await repository.streamMessage('10', '今天头疼').toList();

      expect(capturedOptions.method, 'POST');
      expect(capturedOptions.path, '/conversations/10/messages');
      expect(jsonDecode(capturedBody), {'content': '今天头疼'});
      expect(events, hasLength(3));
      expect((events[0] as ChatDeltaEvent).content, '建议先');
      expect((events[1] as ChatDeltaEvent).content, '休息观察。');
      final done = events[2] as ChatDoneEvent;
      expect(done.assistantMessage.content, '建议先休息观察。');
      expect(done.assistantMessage.model, 'qwen-plus-test');
      expect(done.userMessage.content, '今天头疼');
      expect(done.conversation.title, '今天头疼');
    });

    test('streamMessage 对 503 JSON 错误映射为 ApiException', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          return _streamResponse(
            [
              utf8.encode(jsonEncode({
                'code': 'AI_NOT_CONFIGURED',
                'message': 'AI 服务未配置，请检查模型环境变量',
                'statusCode': 503,
              })),
            ],
            status: 503,
            contentType: 'application/json; charset=utf-8',
          );
        },
      );
      final repository = ChatRepository(apiClient: client);

      await expectLater(
        repository.streamMessage('10', '你好').toList(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'AI_NOT_CONFIGURED')
              .having((e) => e.message, 'message', 'AI 服务未配置，请检查模型环境变量')
              .having((e) => e.statusCode, 'statusCode', 503),
        ),
      );
    });

    test('confirm/dismissProfileProposal 路径正确并解析更新后的消息', () async {
      final calls = <String>[];
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          calls.add('${options.method} ${options.path}');
          final confirmed = options.path.endsWith('/confirm');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {
              'id': '102',
              'role': 2,
              'content': '记入档案提议',
              'createdAt': '2027-01-01T00:00:00.000Z',
              'profileProposals': [
                {
                  'id': 'prop_1',
                  'itemType': 1,
                  'name': '青霉素',
                  'detail': {'reaction': '皮疹'},
                  'status': confirmed ? 'confirmed' : 'dismissed',
                  if (confirmed) 'itemId': '88',
                },
              ],
            },
          });
        },
      );
      final repository = ChatRepository(apiClient: client);

      final confirmed = await repository.confirmProfileProposal('10', '102', 0);
      expect(confirmed.profileProposals.single.isConfirmed, isTrue);
      expect(confirmed.profileProposals.single.itemId, '88');

      final dismissed = await repository.dismissProfileProposal('10', '102', 0);
      expect(dismissed.profileProposals.single.isDismissed, isTrue);

      expect(calls, [
        'POST /conversations/10/messages/102/profile-proposals/0/confirm',
        'POST /conversations/10/messages/102/profile-proposals/0/dismiss',
      ]);
    });

    test('SSE 解析：error 事件、CRLF、注释与无效 JSON 被忽略', () async {
      final input = Stream<String>.fromIterable([
        ': keep-alive\r\n\r\n',
        'event: delta\r\ndata: {"content":"你"}\r\n\r\n',
        'event: unknown\ndata: {"x":1}\n\n',
        'event: delta\ndata: not-json\n\n',
        'event: error\ndata: {"code":"AI_SERVICE_ERROR","message":"AI 服务暂时不可用，请稍后重试"}\n\n',
      ]);
      final events = await parseChatSse(input).toList();
      expect(events, hasLength(2));
      expect((events[0] as ChatDeltaEvent).content, '你');
      expect(
        (events[1] as ChatErrorEvent).message,
        'AI 服务暂时不可用，请稍后重试',
      );
    });
  });
}
