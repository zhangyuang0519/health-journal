import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/application/consent_versions.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/record.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('健康记录列表：首页入口、记录展示、类型筛选与空状态', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
    final membersRepository = FakeMembersRepository()
      ..members = [const Member(id: '1', name: '王奶奶', relation: '奶奶')];
    final recordsRepository = FakeRecordsRepository()
      ..seed('1', [
        HealthRecord(
          id: '9',
          memberId: '1',
          type: RecordTypes.checkup,
          title: '2026 年体检',
          occurredAt: DateTime.utc(2026, 6, 1),
          facility: '市一院',
          items: const [
            RecordItem(
              id: '11',
              name: '血红蛋白',
              valueNum: 100,
              unit: 'g/L',
              refMin: 115,
              refMax: 150,
              refText: '115–150',
              flag: RecordFlags.low,
            ),
            RecordItem(id: '12', name: '白细胞', valueNum: 5, unit: '10^9/L', flag: 0),
          ],
        ),
        HealthRecord(
          id: '10',
          memberId: '1',
          type: RecordTypes.visit,
          occurredAt: DateTime.utc(2026, 6, 3),
          facility: '市一院',
          department: '心内科',
          diagnosis: '原发性高血压',
        ),
        HealthRecord(
          id: '11',
          memberId: '1',
          type: RecordTypes.medication,
          occurredAt: DateTime.utc(2026, 6, 2),
          extra: {'drugName': '氨氯地平', 'dose': '5mg', 'frequency': '每日一次'},
        ),
      ]);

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
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页 → 健康记录
    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();

    expect(find.text('健康记录'), findsOneWidget);

    // 列表按时间倒序展示三条记录
    expect(find.text('2026 年体检'), findsOneWidget);
    expect(find.text('市一院 · 心内科'), findsOneWidget);
    expect(find.text('氨氯地平'), findsOneWidget);
    expect(find.text('2 项指标 · 1 项异常'), findsOneWidget);
    expect(find.text('原发性高血压'), findsOneWidget);
    expect(find.text('5mg · 每日一次'), findsOneWidget);

    // 类型筛选：只看体检报告
    await tester.tap(find.byKey(const Key('records_filter_1')));
    await tester.pumpAndSettle();
    expect(find.text('2026 年体检'), findsOneWidget);
    expect(find.text('市一院 · 心内科'), findsNothing);
    expect(find.text('氨氯地平'), findsNothing);

    // 筛选复诊提醒（无记录）→ 空状态
    await tester.tap(find.byKey(const Key('records_filter_3')));
    await tester.pumpAndSettle();
    expect(find.text('暂无复诊提醒记录'), findsOneWidget);

    // 回到全部
    await tester.tap(find.byKey(const Key('records_filter_all')));
    await tester.pumpAndSettle();
    expect(find.text('2026 年体检'), findsOneWidget);
    expect(find.text('市一院 · 心内科'), findsOneWidget);
  });
}
