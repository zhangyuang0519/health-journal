import 'dart:typed_data';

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
import 'package:health_journal/features/records/data/ocr_media_picker.dart';
import 'package:health_journal/features/records/data/ocr_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/ocr_task.dart';

import '../../helpers/fakes.dart';

class _Harness {
  _Harness({
    required this.localStore,
    required this.recordsRepository,
    required this.ocrRepository,
    required this.picker,
  });

  final InMemoryLocalStore localStore;
  final FakeRecordsRepository recordsRepository;
  final FakeOcrRepository ocrRepository;
  final FakeOcrMediaPicker picker;

  Future<Widget> buildApp() async {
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
          name: '测试妈妈',
          relation: '妈妈',
          gender: 2,
          birthDate: '1985-01-01',
        ),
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
    return ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(localStore),
        tokenStorageProvider.overrideWithValue(tokenStorage),
        authRepositoryProvider.overrideWithValue(authRepository),
        membersRepositoryProvider.overrideWithValue(membersRepository),
        recordsRepositoryProvider.overrideWithValue(recordsRepository),
        ocrRepositoryProvider.overrideWithValue(ocrRepository),
        ocrMediaPickerProvider.overrideWithValue(picker),
      ],
      child: const HealthJournalApp(),
    );
  }
}


Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final verticalScrollable = find.byWidgetPredicate(
    (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: verticalScrollable.first,
  );
  await tester.pumpAndSettle();
}

Future<void> _openOcrUpload(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
  await tester.tap(find.byKey(const Key('home_records_entry')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('records_add_button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('record_add_ocr')));
  await tester.pumpAndSettle();
  expect(find.text('拍照 / 上传识别'), findsOneWidget);
}

void main() {
  testWidgets('上传 PDF 识别体检报告：确认页低置信度高亮、修改后保存为 source=1 记录', (tester) async {
    final harness = _Harness(
      localStore: InMemoryLocalStore(),
      recordsRepository: FakeRecordsRepository(),
      ocrRepository: FakeOcrRepository(),
      picker: FakeOcrMediaPicker(),
    );
    harness.picker.documentResult = PickedOcrFile(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: 'report.pdf',
      mime: 'application/pdf',
    );
    harness.ocrRepository.fetchTaskResult = const OcrTask(
      id: '88',
      memberId: '1',
      recordType: 1,
      status: OcrStatuses.success,
      result: OcrTaskResult(
        recordType: 1,
        title: '体检报告（示例）',
        occurredAt: '2026-06-01',
        facility: '示例医院',
        fieldConfidence: {
          'title': 0.95,
          'facility': 0.92,
          'occurredAt': 0.94,
          'notes': 0.9,
        },
        items: [
          OcrResultItem(
            metricId: '1',
            rawName: '血红蛋白',
            name: '血红蛋白',
            category: '血常规',
            valueNum: 100,
            unit: 'g/L',
            refMin: 115,
            refMax: 150,
            refText: '115–150',
            flag: 2,
            confidence: 0.92,
          ),
          OcrResultItem(
            metricId: '2',
            rawName: '白细胞',
            name: '白细胞计数',
            category: '血常规',
            valueNum: 5.2,
            unit: '10^9/L',
            refMin: 3.5,
            refMax: 9.5,
            refText: '3.5–9.5',
            flag: 0,
            confidence: 0.62,
          ),
        ],
      ),
    );

    await tester.pumpWidget(await harness.buildApp());
    await tester.pumpAndSettle();
    await _openOcrUpload(tester);

    await tester.tap(find.byKey(const Key('ocr_pick_file_button')));
    await tester.pumpAndSettle();

    // 上传与任务创建调用链
    expect(harness.picker.pickDocumentCalls, 1);
    expect(harness.ocrRepository.ticketCalls.single, {
      'memberId': '1',
      'fileName': 'report.pdf',
      'mime': 'application/pdf',
      'sizeBytes': 3,
    });
    expect(harness.ocrRepository.uploadCalls.single['bytes'], 3);
    expect(harness.ocrRepository.completeCalls.single['ossKey'],
        'uploads/1/1/file.pdf');
    expect(harness.ocrRepository.createTaskCalls.single, {
      'memberId': '1',
      'fileIds': ['55'],
      'recordType': 1,
    });
    expect(harness.ocrRepository.fetchTaskCalls, ['88']);

    // 确认页：回填 + 低置信度提示 + 自动标记
    expect(find.text('核对识别结果'), findsOneWidget);
    expect(find.textContaining('识别结果仅供参考'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('ocr_title_field')))
          .controller
          ?.text,
      '体检报告（示例）',
    );
    expect(find.text('血红蛋白'), findsOneWidget);
    expect(find.text('白细胞计数'), findsOneWidget);
    expect(find.text('↓ 偏低'), findsOneWidget);
    expect(find.byKey(const Key('ocr_item_low_confidence_0')), findsNothing);
    expect(find.byKey(const Key('ocr_item_low_confidence_1')), findsOneWidget);

    // 修改低置信度指标的数值
    await tester.enterText(find.byKey(const Key('ocr_item_value_1')), '6.0');
    await tester.pump();

    await _scrollTo(tester, find.byKey(const Key('ocr_save_button')));
    await tester.tap(find.byKey(const Key('ocr_save_button')));
    await tester.pumpAndSettle();

    expect(harness.recordsRepository.createCalls, hasLength(1));
    final call = harness.recordsRepository.createCalls.single;
    expect(call['memberId'], '1');
    expect(call['type'], 1);
    expect(call['source'], 1);
    expect(call['title'], '体检报告（示例）');
    expect(call['occurredAt'], '2026-06-01');
    expect(call['facility'], '示例医院');
    final items = call['items'] as List;
    expect(items, hasLength(2));
    expect(items[0], {
      'name': '血红蛋白',
      'metricId': '1',
      'rawName': '血红蛋白',
      'category': '血常规',
      'valueNum': 100.0,
      'unit': 'g/L',
      'refMin': 115.0,
      'refMax': 150.0,
      'refText': '115–150',
    });
    expect((items[1] as Map)['valueNum'], 6.0);

    // 回到记录列表：展示识别录入标记与异常摘要
    expect(find.text('体检报告（示例）'), findsOneWidget);
    expect(find.textContaining('识别录入'), findsOneWidget);
    expect(find.text('2 项指标 · 1 项异常'), findsOneWidget);
  });

  testWidgets('拍照识别就诊记录：字段低置信度高亮、可修改、保存 source=1', (tester) async {
    final harness = _Harness(
      localStore: InMemoryLocalStore(),
      recordsRepository: FakeRecordsRepository(),
      ocrRepository: FakeOcrRepository(),
      picker: FakeOcrMediaPicker(),
    );
    harness.picker.imageResult = PickedOcrFile(
      bytes: Uint8List.fromList([4, 5, 6, 7]),
      fileName: 'photo.jpg',
      mime: 'image/jpeg',
    );
    harness.ocrRepository.fetchTaskResult = const OcrTask(
      id: '88',
      memberId: '1',
      recordType: 2,
      status: OcrStatuses.success,
      result: OcrTaskResult(
        recordType: 2,
        title: '就诊记录（示例）',
        occurredAt: '2026-06-01',
        facility: '示例医院',
        department: '内科',
        doctor: '张医生',
        diagnosis: '上呼吸道感染，多休息多喝水',
        notes: '遵医嘱按时服药，不适随诊',
        extra: {'prescription': '示例药物', 'fee': '128'},
        fieldConfidence: {
          'title': 0.95,
          'occurredAt': 0.94,
          'facility': 0.93,
          'department': 0.88,
          'doctor': 0.66,
          'diagnosis': 0.81,
          'notes': 0.9,
          'extra.prescription': 0.72,
          'extra.fee': 0.91,
        },
      ),
    );

    await tester.pumpWidget(await harness.buildApp());
    await tester.pumpAndSettle();
    await _openOcrUpload(tester);

    await tester.tap(find.byKey(const Key('ocr_type_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ocr_take_photo_button')));
    await tester.pumpAndSettle();

    expect(harness.picker.pickImageCalls, [true]);
    expect(harness.ocrRepository.createTaskCalls.single['recordType'], 2);
    expect(find.text('核对识别结果'), findsOneWidget);

    // 低置信度字段高亮提示：doctor / diagnosis / extra.prescription
    expect(find.byKey(const Key('ocr_low_confidence_doctor')), findsOneWidget);
    expect(find.byKey(const Key('ocr_low_confidence_facility')), findsNothing);
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const Key('ocr_visit_doctor_field')),
          )
          .controller
          ?.text,
      '张医生',
    );
    await tester.enterText(
      find.byKey(const Key('ocr_visit_doctor_field')),
      '李医生',
    );
    await tester.pump();

    await _scrollTo(tester, find.byKey(const Key('ocr_low_confidence_diagnosis')));
    expect(
      find.byKey(const Key('ocr_low_confidence_diagnosis')),
      findsOneWidget,
    );
    await _scrollTo(
      tester,
      find.byKey(const Key('ocr_low_confidence_extra.prescription')),
    );
    expect(
      find.byKey(const Key('ocr_low_confidence_extra.prescription')),
      findsOneWidget,
    );
    await _scrollTo(tester, find.byKey(const Key('ocr_visit_fee_field')));
    expect(find.byKey(const Key('ocr_low_confidence_extra.fee')), findsNothing);

    await _scrollTo(tester, find.byKey(const Key('ocr_save_button')));
    await tester.tap(find.byKey(const Key('ocr_save_button')));
    await tester.pumpAndSettle();

    expect(harness.recordsRepository.createCalls, hasLength(1));
    final call = harness.recordsRepository.createCalls.single;
    expect(call['type'], 2);
    expect(call['source'], 1);
    expect(call['title'], '就诊记录（示例）');
    expect(call['occurredAt'], '2026-06-01');
    expect(call['facility'], '示例医院');
    expect(call['department'], '内科');
    expect(call['doctor'], '李医生');
    expect(call['diagnosis'], '上呼吸道感染，多休息多喝水');
    expect(call['notes'], '遵医嘱按时服药，不适随诊');
    expect(call['extra'], {'prescription': '示例药物', 'fee': '128'});

    expect(find.text('就诊记录（示例）'), findsOneWidget);
    expect(find.text('上呼吸道感染，多休息多喝水'), findsOneWidget);
  });

  testWidgets('识别失败显示错误并可重试，重试成功后进入确认页', (tester) async {
    final harness = _Harness(
      localStore: InMemoryLocalStore(),
      recordsRepository: FakeRecordsRepository(),
      ocrRepository: FakeOcrRepository(),
      picker: FakeOcrMediaPicker(),
    );
    harness.picker.documentResult = PickedOcrFile(
      bytes: Uint8List.fromList([1]),
      fileName: 'report.pdf',
      mime: 'application/pdf',
    );
    harness.ocrRepository.fetchTaskResults = [
      const OcrTask(
        id: '88',
        memberId: '1',
        recordType: 1,
        status: OcrStatuses.failed,
        error: '识别失败，请重试或手动录入',
      ),
      const OcrTask(
        id: '88',
        memberId: '1',
        recordType: 1,
        status: OcrStatuses.success,
        result: OcrTaskResult(
          recordType: 1,
          title: '恢复成功',
          occurredAt: '2026-06-02',
          items: [
            OcrResultItem(name: '复查指标', valueText: '阴性', confidence: 0.9),
          ],
        ),
      ),
    ];

    await tester.pumpWidget(await harness.buildApp());
    await tester.pumpAndSettle();
    await _openOcrUpload(tester);
    await tester.tap(find.byKey(const Key('ocr_pick_file_button')));
    await tester.pumpAndSettle();

    expect(find.text('识别失败，请重试或手动录入'), findsOneWidget);
    expect(find.byKey(const Key('ocr_confirm_retry_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ocr_confirm_retry_button')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('ocr_title_field')))
          .controller
          ?.text,
      '恢复成功',
    );
    expect(harness.ocrRepository.fetchTaskCalls, ['88', '88']);
  });

  testWidgets('文件超过 10MB 时本地拦截并提示', (tester) async {
    final harness = _Harness(
      localStore: InMemoryLocalStore(),
      recordsRepository: FakeRecordsRepository(),
      ocrRepository: FakeOcrRepository(),
      picker: FakeOcrMediaPicker(),
    );
    harness.picker.documentResult = PickedOcrFile(
      bytes: Uint8List(ocrMaxUploadBytes + 1),
      fileName: 'huge.pdf',
      mime: 'application/pdf',
    );

    await tester.pumpWidget(await harness.buildApp());
    await tester.pumpAndSettle();
    await _openOcrUpload(tester);
    await tester.tap(find.byKey(const Key('ocr_pick_file_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('单个文件不能超过 10MB'), findsOneWidget);
    expect(harness.ocrRepository.ticketCalls, isEmpty);
  });
}
