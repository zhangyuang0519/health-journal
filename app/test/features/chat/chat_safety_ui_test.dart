import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health_journal/app/app.dart';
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
  testWidgets('AI 对话页：偏题引导快捷卡片、点击发送健康问题、红旗 120 横幅',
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
      ..members = [const Member(id: '1', name: '王奶奶', relation: '奶奶')];
    final chatRepository = FakeChatRepository();

    await localStore.setJson('auth.cached_user', authRepository.me.toJson());
    await localStore.setJson('consent:1:privacy', {
      'version': ConsentVersions.privacy,
      'acceptedAt': '2026-12-31T00:00:00.000Z',
    });
    await localStore.setJson('consent:1:sensitive_health', {
      'version': ConsentVersions.sensitiveHealth,
      'acceptedAt': '2026-12-31T00:00:00.000Z',
    });

    final now = '2026-12-31T06:00:00.000Z';
    chatRepository.onStream = (conversationId, content) async* {
      final conversation = Conversation(
        id: conversationId,
        memberId: '1',
        title: content,
        lastMessageAt: now,
        createdAt: now,
        updatedAt: now,
      );
      if (content == '帮我写首诗') {
        yield ChatDoneEvent(
          userMessage: ChatMessage(
            id: '301',
            role: 1,
            content: content,
            intent: 6,
            isOffTopic: true,
            createdAt: now,
          ),
          assistantMessage: ChatMessage(
            id: '302',
            role: 2,
            content: '这个问题超出了我的能力范围。我是健康助手，可以帮您解答健康问题。',
            intent: 6,
            isOffTopic: true,
            createdAt: now,
          ),
          conversation: conversation,
        );
        return;
      }
      if (content == '胸口疼喘不上气') {
        yield ChatDoneEvent(
          userMessage: ChatMessage(
            id: '401',
            role: 1,
            content: content,
            intent: 1,
            redFlagHit: true,
            createdAt: now,
          ),
          assistantMessage: ChatMessage(
            id: '402',
            role: 2,
            content: '请立即拨打 120 或前往最近医院急诊。',
            intent: 1,
            redFlagHit: true,
            createdAt: now,
          ),
          conversation: conversation,
        );
        return;
      }
      yield ChatDoneEvent(
        userMessage: ChatMessage(
          id: '501',
          role: 1,
          content: content,
          intent: 1,
          createdAt: now,
        ),
        assistantMessage: ChatMessage(
          id: '502',
          role: 2,
          content: '血压高建议低盐饮食，规律监测血压。',
          intent: 1,
          createdAt: now,
        ),
        conversation: conversation,
      );
    };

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
    await tester.tap(find.byKey(const Key('home_chat_entry')));
    await tester.pumpAndSettle();

    // 初始无红旗横幅、无快捷卡片
    expect(find.byKey(const Key('chat_red_flag_banner')), findsNothing);
    expect(find.byKey(const Key('chat_quick_card_0')), findsNothing);

    // 偏题回答后出现 3 个快捷卡片
    await tester.enterText(find.byKey(const Key('chat_input_field')), '帮我写首诗');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_quick_card_0')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_1')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_2')), findsOneWidget);
    expect(find.text('血压高平时吃什么要注意？'), findsOneWidget);
    expect(find.byKey(const Key('chat_red_flag_banner')), findsNothing);

    // 点击快捷卡片直接发送健康问题，回答后卡片消失
    await tester.tap(find.byKey(const Key('chat_quick_card_0')));
    await tester.pumpAndSettle();
    expect(chatRepository.streamCalls.last['content'], '血压高平时吃什么要注意？');
    expect(find.text('血压高建议低盐饮食，规律监测血压。'), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_0')), findsNothing);
    expect(find.byKey(const Key('chat_red_flag_banner')), findsNothing);

    // 红旗症状命中后顶部出现 120 横幅
    await tester.enterText(
      find.byKey(const Key('chat_input_field')),
      '胸口疼喘不上气',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat_red_flag_banner')), findsOneWidget);
    expect(
      find.text(
        '紧急提示：请立即拨打 120 或前往最近医院急诊。如有情绪危机，可拨打全国心理援助热线 12356。',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('chat_quick_card_0')), findsNothing);

    // 新建空对话后横幅清除
    await tester.tap(find.byKey(const Key('chat_new_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat_red_flag_banner')), findsNothing);
  });
}
