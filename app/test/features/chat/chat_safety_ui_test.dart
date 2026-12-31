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
  testWidgets('AI 对话页：偏题前三次无快捷卡片、第四次才出现并发送健康问题、红旗 120 横幅',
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

    const quickReplies = [
      '血压高平时吃什么要注意？',
      '最近总是睡不好怎么办？',
      '体检报告上的箭头要紧吗？',
    ];
    const offTopicStages = [
      '这个问题超出了我的能力范围。我是健康助手，可以帮您解答健康问题。',
      '我只会聊健康相关的话题哦。您可以问我关于【王奶奶】的血压、用药或饮食的问题。',
      '这是第三次提醒啦，我只能回答健康和医疗相关的问题。下面这些问题您可以试试：',
    ];
    var offTopicCount = 0;
    const now = '2026-12-31T06:00:00.000Z';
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
        offTopicCount += 1;
        final fixed = offTopicCount >= 4;
        yield ChatDoneEvent(
          userMessage: ChatMessage(
            id: 'off-u-$offTopicCount',
            role: 1,
            content: content,
            intent: 6,
            isOffTopic: true,
            createdAt: now,
          ),
          assistantMessage: ChatMessage(
            id: 'off-a-$offTopicCount',
            role: 2,
            content: fixed
                ? '我是健康纪的 AI 健康助手，只能解答健康与医疗相关的问题。（本条为系统自动回复）'
                : offTopicStages[offTopicCount - 1],
            intent: 6,
            isOffTopic: true,
            quickReplies: offTopicCount >= 3 ? quickReplies : const <String>[],
            createdAt: now,
          ),
          conversation: conversation,
        );
        return;
      }
      if (content == '胸口疼喘不上气') {
        yield ChatDoneEvent(
          userMessage: ChatMessage(
            id: 'flag-u',
            role: 1,
            content: content,
            intent: 1,
            redFlagHit: true,
            createdAt: now,
          ),
          assistantMessage: ChatMessage(
            id: 'flag-a',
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
          id: 'health-u',
          role: 1,
          content: content,
          intent: 1,
          createdAt: now,
        ),
        assistantMessage: ChatMessage(
          id: 'health-a',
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

    // 前 2 次偏题：只有递进引导话术，不出现快捷卡片
    for (var i = 1; i <= 2; i += 1) {
      await tester.enterText(
        find.byKey(const Key('chat_input_field')),
        '帮我写首诗',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('chat_send_button')));
      await tester.pumpAndSettle();
      expect(offTopicCount, i);
      expect(find.byKey(const Key('chat_quick_card_0')), findsNothing);
      expect(find.textContaining('您可以试试问'), findsNothing);
    }

    // 第 3 次：话术说“下面这些问题您可以试试”，此时就出现 3 个快捷卡片
    await tester.enterText(find.byKey(const Key('chat_input_field')), '帮我写首诗');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();
    expect(offTopicCount, 3);
    expect(find.textContaining('第三次提醒'), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_0')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_1')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_2')), findsOneWidget);
    expect(find.text('血压高平时吃什么要注意？'), findsOneWidget);
    expect(find.byKey(const Key('chat_red_flag_banner')), findsNothing);

    // 第 4 次：固定话术 + 3 个快捷卡片继续展示
    await tester.enterText(find.byKey(const Key('chat_input_field')), '帮我写首诗');
    await tester.pump();
    await tester.tap(find.byKey(const Key('chat_send_button')));
    await tester.pumpAndSettle();
    expect(offTopicCount, 4);
    expect(find.textContaining('本条为系统自动回复'), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_0')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_1')), findsOneWidget);
    expect(find.byKey(const Key('chat_quick_card_2')), findsOneWidget);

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
