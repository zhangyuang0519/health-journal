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
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/metric.dart';

import '../../helpers/fakes.dart';

Metric vitalMetric(
  String id,
  String code,
  String name,
  String unit, {
  double? min,
  double? max,
  String text = '',
}) =>
    Metric.fromJson({
      'id': id,
      'code': code,
      'name': name,
      'aliases': [code],
      'category': '体格与生命体征',
      'defaultUnit': unit,
      'conversions': const {},
      'isTrendable': true,
      'refRules': [
        {
          'sex': 'all',
          'ageMin': 18,
          'ageMax': 150,
          'min': ?min,
          'max': ?max,
          'text': text,
        },
      ],
    });

void main() {
  testWidgets('日常测量快捷录入：血压异常标记、类型切换、草稿保存、保存/编辑/删除', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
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
    final metricsRepository = FakeMetricsRepository()
      ..metrics = [
        vitalMetric('2', 'SBP', '收缩压', 'mmHg', min: 90, max: 139, text: '90–139'),
        vitalMetric('3', 'DBP', '舒张压', 'mmHg', min: 60, max: 89, text: '60–89'),
        vitalMetric('4', 'GLU', '空腹血糖', 'mmol/L', min: 3.9, max: 6.1, text: '3.9–6.1'),
        vitalMetric('5', 'BW', '体重', 'kg'),
        vitalMetric('6', 'BT', '体温', '℃', min: 36.0, max: 37.0, text: '36.0–37.0'),
        vitalMetric('7', 'HR', '心率', '次/分', min: 60, max: 100, text: '60–100'),
      ];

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
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页 → 健康记录 → 添加 → 日常测量
    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('records_add_button')));
    await tester.pumpAndSettle();
    final dailyOption = find.byKey(const Key('record_add_type_4'));
    if (dailyOption.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        dailyOption,
        80,
        scrollable: find.descendant(
          of: find.byKey(const Key('record_add_type_list')),
          matching: find.byType(Scrollable),
        ),
      );
    } else {
      await tester.ensureVisible(dailyOption);
    }
    await tester.pumpAndSettle();
    await tester.tap(dailyOption);
    await tester.pumpAndSettle();
    expect(find.text('新增日常测量'), findsOneWidget);

    // 默认血压：收缩压 150 偏高，舒张压 85 正常
    await tester.enterText(find.byKey(const Key('daily_value_sbp')), '150');
    await tester.pump();
    expect(find.text('↑ 偏高'), findsOneWidget);
    expect(find.text('参考范围 90–139 mmHg'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('daily_value_dbp')), '85');
    await tester.pump();
    expect(find.text('正常'), findsOneWidget);
    expect(find.text('参考范围 60–89 mmHg'), findsOneWidget);

    // 切到体重（无参考范围），再切回血压值保留
    await tester.tap(find.byKey(const Key('daily_type_weight')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('daily_value_weight')), findsOneWidget);
    expect(find.byKey(const Key('daily_value_sbp')), findsNothing);
    await tester.tap(find.byKey(const Key('daily_type_bp')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('daily_value_sbp')))
          .controller
          ?.text,
      '150',
    );

    final dateText = tester
        .widget<TextFormField>(find.byKey(const Key('daily_date_field')))
        .controller
        ?.text;
    expect(dateText, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));

    // 草稿自动保存
    final draftRaw = localStore.debugValues['record_draft:1:4:new'] as String?;
    expect(draftRaw, isNotNull);
    expect(draftRaw, contains('150'));

    // 保存
    await tester.ensureVisible(find.byKey(const Key('daily_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('daily_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.createCalls, hasLength(1));
    final createCall = recordsRepository.createCalls.single;
    expect(createCall['type'], 4);
    final occurredAt = DateTime.parse(createCall['occurredAt'] as String);
    expect(occurredAt.isUtc, isTrue);
    final items = createCall['items'] as List;
    expect(items, hasLength(2));
    expect(items[0], {
      'name': '收缩压',
      'metricId': '2',
      'rawName': '收缩压',
      'category': '体格与生命体征',
      'valueNum': 150.0,
      'unit': 'mmHg',
    });
    expect(items[1], {
      'name': '舒张压',
      'metricId': '3',
      'rawName': '舒张压',
      'category': '体格与生命体征',
      'valueNum': 85.0,
      'unit': 'mmHg',
    });
    expect(localStore.debugValues.containsKey('record_draft:1:4:new'), isFalse);

    // 列表中看到记录与摘要
    expect(find.text('日常测量'), findsWidgets);
    expect(find.text('收缩压 150 mmHg，舒张压 85 mmHg'), findsOneWidget);

    // 编辑：回填并修改舒张压
    await tester.tap(find.byKey(const Key('record_card_700')));
    await tester.pumpAndSettle();
    expect(find.text('编辑日常测量'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('daily_value_sbp')))
          .controller
          ?.text,
      '150',
    );
    await tester.enterText(find.byKey(const Key('daily_value_dbp')), '80');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('daily_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('daily_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.updateCalls, hasLength(1));
    final updatePayload =
        recordsRepository.updateCalls.single['payload'] as Map<String, dynamic>;
    final updatedItems = updatePayload['items'] as List;
    expect(updatedItems, hasLength(2));
    expect((updatedItems[1] as Map)['valueNum'], 80.0);

    // 删除
    await tester.tap(find.byKey(const Key('record_card_700')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record_delete_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record_delete_confirm_button')));
    await tester.pumpAndSettle();
    expect(recordsRepository.deleteCalls, ['700']);
    expect(find.text('还没有健康记录'), findsOneWidget);
  });

  testWidgets('日常测量：未填写测量值与非法数字给出提示', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
    final membersRepository = FakeMembersRepository()
      ..members = [const Member(id: '1', name: '王奶奶')];
    final recordsRepository = FakeRecordsRepository();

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
          metricsRepositoryProvider.overrideWithValue(FakeMetricsRepository()),
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('records_add_button')));
    await tester.pumpAndSettle();
    final dailyOption = find.byKey(const Key('record_add_type_4'));
    if (dailyOption.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        dailyOption,
        80,
        scrollable: find.descendant(
          of: find.byKey(const Key('record_add_type_list')),
          matching: find.byType(Scrollable),
        ),
      );
    } else {
      await tester.ensureVisible(dailyOption);
    }
    await tester.pumpAndSettle();
    await tester.tap(dailyOption);
    await tester.pumpAndSettle();

    // 未填任何测量值
    await tester.ensureVisible(find.byKey(const Key('daily_save_button')));
    await tester.tap(find.byKey(const Key('daily_save_button')));
    await tester.pump();
    expect(find.text('请至少填写一项测量值'), findsOneWidget);

    // 非数字输入
    await tester.enterText(find.byKey(const Key('daily_value_sbp')), 'abc');
    await tester.pump();
    await tester.tap(find.byKey(const Key('daily_save_button')));
    await tester.pump();
    expect(find.text('「收缩压」请输入数字'), findsOneWidget);
    expect(recordsRepository.createCalls, isEmpty);
  });
}
