import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/application/consent_versions.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/chat/data/chat_repository.dart';
import 'package:health_journal/features/chat/domain/chat_message.dart';
import 'package:health_journal/features/chat/domain/chat_stream_event.dart';
import 'package:health_journal/features/chat/domain/conversation.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('AI 对话页：历史恢复、当前成员横幅、流式输出、草稿、会话切换、成员切换',
      (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(
        id: '1',
        nickname: '测试用户',
        currentMemberId: '1',
      );
    final membersRepository = FakeMembersRepository()
      ..members = [
        const Member(id: '1', name: '王奶奶', relation: '奶奶'),
        const Member(id: '2', name: '小明', relation: '儿子'),
      ];
    final chatRepository = FakeChatRepository()
      ..seedConversation(
        const Conversation(
          id: '10',
          memberId: '1',
          title: '旧会话',
          lastMessageAt: '2026-12-31T05:00:00.000Z',
          createdAt: '2026-12-31T04:00:00.000Z',
          updatedAt: '2026-12-31T05:00:00.000Z',
        ),
        const [
          ChatMessage(id: '101', role: 1, content: '昨天头疼'),
          ChatMessage(id: '102', role: 2, content: '建议多休息'),
        ],
      );

    await localStore.setJson('auth.cached_user', authRepository.me.toJson());
    await localStore.setJson('consent:1:privacy', {
      'version': ConsentVersions.privacy,
      'acceptedAt': '2026-12-31T00:00:00.000Z',
    });
    await localStore.setJson('consent:1:sensitive_health', {
      'version': ConsentVersions.sensitiveHealth,
      'acceptedAt': '2026-12-31T00:00:00.000Z',
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(localStore),
          tokenStorageProvider.overrideWithValue(tokenStorage),
          authRepositoryProvider.overrideWithValue(authRepository),
          membersRepositoryProvider.overrideWithValue(membersRepository),
          chatRepositoryProvider.overrideWithValue(chatRepository),
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页 AI 健康助手入口 → 对话页
    await tester.tap(find.byKey(const Key('home_chat_entry')));
    await tester.pumpAndSettle();

    expect(find.text('AI 健康助手'), findsOneWidget);
    expect(find.byKey(const Key('chat_member_banner')), findsOneWidget);
    expect(find.text('当前成员：王奶奶（奶奶）'), findsOneWidget);
    // 历史消息恢复
    expect(find.text('昨天头疼'), findsOneWidget);
    expect(find.text('建议多休息'), findsOneWidget);
    expect(find.text('AI 生成，仅供参考'), findsWidgets);
    expect(
      find.text('以上内容由 AI 生成，仅供参考，不能替代医生的专业意见；如有不适请及时就医。'),
      findsOneWidget,
    );

    // 草稿自动保存
    await tester.enterText(find.byKey(const Key('chat_input_field')), '今天头疼');
    await tester.pumpAndSettle();
    expect((await localStore.getJson('chat_draft:1'))?['text'], '今天头疼');

    // 流式回答（SSE 事件流）
    final now = '2026-12-31T06:00:00.000Z';
    chatRepository.onStream = (_, _) async* {
      yield const ChatDeltaEvent('建议先');
      yield const ChatDeltaEvent('休息。');
      yield ChatDoneEvent(
        userMessage: ChatMessage(
          id: '201',
          role: 1,
          content: '今天头疼',
          createdAt: now,
        ),
        assistantMessage: ChatMessage(
          id: '202',
          role: 2,
          content: '建议先休息。',
          createdAt: now,
        ),
        conversation: const Conversation(
          id: '10',
          memberId: '1',
          title: '今天头疼',
          lastMessageAt: '2026-12-31T06:00:00.000Z',
          createdAt: '2026-12-31T04:00:00.000Z',
          updatedAt: '2026-12-31T06:00:00.000Z',
        ),
      );
    };
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();

    expect(chatRepository.streamCalls.single['content'], '今天头疼');
    expect(find.text('今天头疼'), findsWidgets);
    expect(find.text('建议先休息。'), findsOneWidget);
    expect(find.text('正在生成回答…'), findsNothing);
    // 新回答带上「AI 生成，仅供参考」标识
    expect(find.text('AI 生成，仅供参考'), findsNWidgets(2));
    expect(await localStore.getJson('chat_draft:1'), isNull);
    final inputField =
        tester.widget<TextField>(find.byKey(const Key('chat_input_field')));
    expect(inputField.controller?.text, isEmpty);

    // 新建会话 → 空状态
    await tester.tap(find.byKey(const Key('chat_new_button')));
    await tester.pumpAndSettle();
    expect(find.text('您好，我是健康纪 AI 健康助手'), findsOneWidget);
    expect(chatRepository.createdConversationMembers, ['1']);

    // 会话记录切回旧会话
    await tester.tap(find.byKey(const Key('chat_history_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_conversation_10')), findsOneWidget);
    expect(find.byKey(const Key('chat_conversation_900')), findsOneWidget);
    await tester.tap(find.byKey(const Key('chat_conversation_10')));
    await tester.pumpAndSettle();
    expect(find.text('昨天头疼'), findsOneWidget);
    expect(find.text('建议多休息'), findsOneWidget);

    // 顶部横幅切换成员 → 对话页按新成员隔离
    await tester.tap(find.byKey(const Key('chat_switch_member_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_switcher_item_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_switch_confirm_button')));
    await tester.pumpAndSettle();

    expect(find.text('当前成员：小明（儿子）'), findsOneWidget);
    expect(find.text('昨天头疼'), findsNothing);
    expect(find.text('您好，我是健康纪 AI 健康助手'), findsOneWidget);
    expect(chatRepository.fetchConversationsCalls, greaterThanOrEqualTo(2));

    // 发送失败时提示错误并保留输入内容（草稿不丢）
    chatRepository.onStream = (_, _) => Stream<ChatStreamEvent>.error(
          const ApiException(
            code: 'NETWORK_ERROR',
            message: '网络连接失败，请检查网络后重试',
          ),
        );
    await tester.enterText(find.byKey(const Key('chat_input_field')), '小明咳嗽');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();
    final inputAfterFailure =
        tester.widget<TextField>(find.byKey(const Key('chat_input_field')));
    expect(inputAfterFailure.controller?.text, '小明咳嗽');
    expect((await localStore.getJson('chat_draft:2'))?['text'], '小明咳嗽');
  });
}
