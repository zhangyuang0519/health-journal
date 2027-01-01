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
import 'package:health_journal/features/records/data/trend_repository.dart';
import 'package:health_journal/features/records/domain/trend.dart';

import '../../helpers/fakes.dart';

Future<FakeTrendRepository> _pumpApp(
  WidgetTester tester, {
  required FakeTrendRepository trendRepository,
}) async {
  final localStore = InMemoryLocalStore();
  final tokenStorage = FakeTokenStorage(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
  );
  final authRepository = FakeAuthRepository()
    ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
  final membersRepository = FakeMembersRepository()
    ..members = [const Member(id: '1', name: '王奶奶', relation: '奶奶')];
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
        recordsRepositoryProvider.overrideWithValue(FakeRecordsRepository()),
        trendRepositoryProvider.overrideWithValue(trendRepository),
      ],
      child: const HealthJournalApp(),
    ),
  );
  await tester.pumpAndSettle();
  return trendRepository;
}

Future<void> _openTrendList(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
  await tester.tap(find.byKey(const Key('home_records_entry')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('records_trend_button')));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final verticalScrollable = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: verticalScrollable.first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('指标趋势：记录页入口 → 指标列表 → 折线图、参考区间与数据点', (tester) async {
    final trendRepository = FakeTrendRepository()
      ..seedMetrics('1', [
        TrendMetricSummary(
          code: 'GLU',
          name: '空腹血糖',
          category: '血糖',
          unit: 'mmol/L',
          pointCount: 2,
          latestValue: 6.77,
          latestFlag: 1,
          latestAt: DateTime.utc(2026, 6, 1),
        ),
      ])
      ..seedSeries(
        '1',
        TrendSeries(
          code: 'GLU',
          name: '空腹血糖',
          category: '血糖',
          defaultUnit: 'mmol/L',
          unit: 'mmol/L',
          reference: const TrendReference(
            min: 3.9,
            max: 6.1,
            text: '3.9–6.1',
            source: 'record',
          ),
          points: [
            TrendPoint(
              recordId: '9',
              recordType: 1,
              recordTitle: '体检',
              occurredAt: DateTime.utc(2026, 5, 1),
              valueNum: 5.2,
              unit: 'mmol/L',
              sourceUnit: 'mmol/L',
              refMin: 3.9,
              refMax: 6.1,
              refText: '3.9-6.1',
              flag: 0,
            ),
            TrendPoint(
              recordId: '10',
              recordType: 4,
              occurredAt: DateTime.utc(2026, 6, 1),
              valueNum: 6.77,
              unit: 'mmol/L',
              sourceUnit: 'mg/dL',
              converted: true,
              refMin: 3.9,
              refMax: 6.1,
              refText: '3.9-6.1',
              flag: 1,
            ),
          ],
        ),
      );

    await _pumpApp(tester, trendRepository: trendRepository);
    await _openTrendList(tester);

    expect(find.text('指标趋势'), findsOneWidget);
    expect(find.byKey(const Key('trend_metric_GLU')), findsOneWidget);
    expect(find.text('空腹血糖'), findsOneWidget);
    expect(find.text('最近：6.77 mmol/L · 偏高'), findsOneWidget);
    expect(find.textContaining('共 2 次记录'), findsOneWidget);

    await tester.tap(find.byKey(const Key('trend_metric_GLU')));
    await tester.pumpAndSettle();

    expect(trendRepository.seriesRequests, ['1:GLU']);
    expect(find.byKey(const Key('trend_line_chart')), findsOneWidget);
    expect(find.byKey(const Key('trend_series_name')), findsOneWidget);
    expect(find.text('空腹血糖'), findsOneWidget);
    expect(find.text('单位：mmol/L'), findsOneWidget);
    expect(
      find.text('不同记录的单位已统一换算为 mmol/L。'),
      findsOneWidget,
    );
    expect(
      find.text('参考范围：3.9–6.1 mmol/L'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('trend_point_0')), findsOneWidget);
    expect(find.text('5.2 mmol/L'), findsOneWidget);
    await _scrollTo(tester, find.byKey(const Key('trend_point_1')));
    expect(find.byKey(const Key('trend_point_1')), findsOneWidget);
    expect(find.text('6.77 mmol/L'), findsOneWidget);
    expect(find.text('偏高'), findsOneWidget);
    expect(find.textContaining('由 mg/dL 换算'), findsOneWidget);
  });

  testWidgets('指标趋势：无数据时显示空状态', (tester) async {
    final trendRepository = FakeTrendRepository();
    await _pumpApp(tester, trendRepository: trendRepository);
    await _openTrendList(tester);

    expect(find.byKey(const Key('trend_metrics_empty')), findsOneWidget);
    expect(find.text('暂无可查看趋势的指标'), findsOneWidget);
  });

  testWidgets('指标趋势：只有一个点时提示再记录一次', (tester) async {
    final trendRepository = FakeTrendRepository()
      ..seedMetrics('1', [
        TrendMetricSummary(
          code: 'SBP',
          name: '收缩压',
          category: '体格与生命体征',
          unit: 'mmHg',
          pointCount: 1,
          latestValue: 128,
          latestFlag: 0,
          latestAt: DateTime.utc(2026, 6, 1),
        ),
      ])
      ..seedSeries(
        '1',
        TrendSeries(
          code: 'SBP',
          name: '收缩压',
          category: '体格与生命体征',
          defaultUnit: 'mmHg',
          unit: 'mmHg',
          reference: const TrendReference(
            min: 90,
            max: 139,
            text: '90–139',
            source: 'metric_default',
          ),
          points: [
            TrendPoint(
              recordId: '21',
              recordType: 4,
              occurredAt: DateTime.utc(2026, 6, 1),
              valueNum: 128,
              unit: 'mmHg',
              sourceUnit: 'mmHg',
              flag: 0,
            ),
          ],
        ),
      );

    await _pumpApp(tester, trendRepository: trendRepository);
    await _openTrendList(tester);
    await tester.tap(find.byKey(const Key('trend_metric_SBP')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('trend_line_chart')), findsOneWidget);
    expect(find.byKey(const Key('trend_single_point_hint')), findsOneWidget);
    expect(
      find.textContaining('再记录一次「收缩压」'),
      findsOneWidget,
    );
    expect(find.textContaining('标准词典默认值'), findsOneWidget);
  });
}
