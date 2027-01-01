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
import 'package:health_journal/features/chat/domain/chat_cards.dart';
import 'package:health_journal/features/chat/domain/chat_message.dart';
import 'package:health_journal/features/chat/domain/conversation.dart';
import 'package:health_journal/features/members/data/health_items_repository.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('AI 对话页：快捷记录卡片跳转预填表单；档案提议确认后标记已记入档案',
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
        const Member(
          id: '1',
          name: '王奶奶',
          relation: '奶奶',
          gender: 2,
          birthDate: '1955-03-08',
        ),
      ];
    final recordsRepository = FakeRecordsRepository();
    final metricsRepository = FakeMetricsRepository();
    final healthItemsRepository = FakeHealthItemsRepository();
    final chatRepository = FakeChatRepository()
      ..seedConversation(
        const Conversation(
          id: '10',
          memberId: '1',
          title: '最近血糖怎么样',
          lastMessageAt: '2027-01-01T05:00:00.000Z',
          createdAt: '2027-01-01T04:00:00.000Z',
          updatedAt: '2027-01-01T05:00:00.000Z',
        ),
        const [
          ChatMessage(id: '101', role: 1, content: '我最近血糖怎么样'),
          ChatMessage(
            id: '102',
            role: 2,
            content: '最近一次空腹血糖 6.1 mmol/L，可以记一次指尖血糖。',
            quickRecordCards: [
              QuickRecordCard(
                id: 'qrc_1',
                recordType: 4,
                dailyKind: 'glu',
                title: '记录一次血糖',
                items: [
                  QuickRecordCardItem(
                    code: 'GLU',
                    name: '空腹血糖',
                    value: '6.1',
                    unit: 'mmol/L',
                  ),
                ],
              ),
            ],
            profileProposals: [
              ProfileProposal(
                id: 'prop_1',
                itemType: 1,
                name: '青霉素',
                detail: {'reaction': '皮疹'},
              ),
            ],
          ),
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
          recordsRepositoryProvider.overrideWithValue(recordsRepository),
          metricsRepositoryProvider.overrideWithValue(metricsRepository),
          healthItemsRepositoryProvider.overrideWithValue(healthItemsRepository),
          chatRepositoryProvider.overrideWithValue(chatRepository),
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home_chat_entry')));
    await tester.pumpAndSettle();

    // 快捷记录卡片与档案提议卡片渲染在助手消息下方
    expect(find.text('记录一次血糖'), findsOneWidget);
    expect(find.text('空腹血糖 6.1 mmol/L'), findsOneWidget);
    expect(find.text('去记录'), findsOneWidget);
    expect(find.text('记入档案 · 过敏史'), findsOneWidget);
    expect(find.text('青霉素（反应：皮疹）'), findsOneWidget);

    // 确认记入档案：调用确认接口并把卡片标记为已记入
    await tester.tap(
      find.byKey(const ValueKey('chat_proposal_confirm_prop_1')),
    );
    await tester.pumpAndSettle();
    expect(chatRepository.confirmProposalCalls.single, {
      'conversationId': '10',
      'messageId': '102',
      'index': 0,
    });
    expect(find.text('已记入健康档案'), findsWidgets);
    expect(
      find.byKey(const ValueKey('chat_proposal_confirm_prop_1')),
      findsNothing,
    );

    // 点击快捷记录卡片：跳转日常测量表单并预填血糖 6.1
    await tester.tap(
      find.byKey(const ValueKey('chat_quick_record_card_102_0')),
    );
    await tester.pumpAndSettle();
    expect(find.text('新增日常测量'), findsOneWidget);
    final gluField = tester.widget<TextFormField>(
      find.byKey(const Key('daily_value_glu')),
    );
    expect(gluField.controller?.text, '6.1');
  });
}
