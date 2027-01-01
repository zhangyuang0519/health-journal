import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/domain/metric.dart';
import 'package:health_journal/features/records/domain/record.dart';
import 'package:health_journal/features/records/domain/record_item_draft.dart';

Metric hgb() => Metric.fromJson({
      'id': '1',
      'code': 'HGB',
      'name': '血红蛋白',
      'aliases': ['血色素'],
      'category': '血常规',
      'defaultUnit': 'g/L',
      'conversions': {'g/L': 1, 'g/dL': 10},
      'isTrendable': true,
      'refRules': [
        {
          'sex': 'female',
          'ageMin': 18,
          'ageMax': 150,
          'min': 115,
          'max': 150,
          'text': '115–150',
        },
      ],
    });

final now = DateTime(2026, 6, 1);

RecordItemDraft draftFromHgb() => RecordItemDraft.fromMetric(
      hgb(),
      memberGender: 2,
      memberBirthDate: '1985-01-01',
      now: now,
    );

void main() {
  group('RecordItemDraft', () {
    test('从标准指标创建：带出名称/分类/默认单位与自动参考范围', () {
      final draft = draftFromHgb();
      expect(draft.metricId, '1');
      expect(draft.name, '血红蛋白');
      expect(draft.category, '血常规');
      expect(draft.unit, 'g/L');
      expect(draft.refsAuto, isTrue);
      final refs = draft.effectiveReference;
      expect(refs.min, 115);
      expect(refs.max, 150);
      expect(refs.display, '115–150');

      draft.valueText = '100';
      expect(draft.flag, RecordFlags.low);
      final payload = draft.toPayload();
      expect(payload, {
        'name': '血红蛋白',
        'metricId': '1',
        'rawName': '血红蛋白',
        'category': '血常规',
        'valueNum': 100.0,
        'unit': 'g/L',
      });
      expect(payload.containsKey('refMin'), isFalse);
      expect(payload.containsKey('refMax'), isFalse);
    });

    test('单位可换算时按默认单位比对 flag，payload 仍由后端换算', () {
      final draft = draftFromHgb()
        ..unit = 'g/dL'
        ..valueText = '10';
      expect(draft.effectiveReference.min, 115);
      expect(draft.flag, RecordFlags.low);
      final payload = draft.toPayload();
      expect(payload['valueNum'], 10.0);
      expect(payload['unit'], 'g/dL');
      expect(payload.containsKey('refMin'), isFalse);
    });

    test('单位不可换算时不套用默认参考范围', () {
      final draft = draftFromHgb()
        ..unit = '未知单位'
        ..valueText = '100';
      expect(draft.effectiveReference.isEmpty, isTrue);
      expect(draft.flag, isNull);
    });

    test('手工覆盖参考范围（报告印刷值优先）后随 payload 发送', () {
      final draft = draftFromHgb()..valueText = '100';
      expect(draft.flag, RecordFlags.low);
      draft.overrideReference(min: 90, max: 110, text: '90-110');
      expect(draft.refsAuto, isFalse);
      expect(draft.flag, RecordFlags.normal);
      final payload = draft.toPayload();
      expect(payload['refMin'], 90);
      expect(payload['refMax'], 110);
      expect(payload['refText'], '90-110');
    });

    test('非数值结果按 valueText 提交，不判定 flag', () {
      final custom = RecordItemDraft(
        name: '尿蛋白',
        rawName: '尿蛋白',
        memberGender: 2,
        memberBirthDate: '1985-01-01',
        now: now,
      )..valueText = '阴性';
      expect(custom.numericValue, isNull);
      expect(custom.nonNumericText, '阴性');
      expect(custom.flag, isNull);
      expect(custom.toPayload(), {
        'name': '尿蛋白',
        'rawName': '尿蛋白',
        'valueText': '阴性',
      });
    });

    test('从已有记录项回填：显式参考范围、格式化数值', () {
      const item = RecordItem(
        id: '11',
        metricId: '1',
        name: '血红蛋白',
        category: '血常规',
        valueNum: 120,
        unit: 'g/L',
        refMin: 115,
        refMax: 150,
        refText: '115–150',
        flag: 0,
      );
      final draft = RecordItemDraft.fromRecordItem(
        item,
        memberGender: 2,
        memberBirthDate: '1985-01-01',
        now: now,
      );
      expect(draft.valueText, '120');
      expect(draft.refsAuto, isFalse);
      expect(draft.flag, RecordFlags.normal);
      final payload = draft.toPayload();
      expect(payload, {
        'name': '血红蛋白',
        'metricId': '1',
        'rawName': '血红蛋白',
        'category': '血常规',
        'valueNum': 120.0,
        'unit': 'g/L',
        'refMin': 115.0,
        'refMax': 150.0,
        'refText': '115–150',
      });
    });

    test('toJson/fromJson 往返保留词典与数值', () {
      final draft = draftFromHgb()..valueText = '100';
      final restored = RecordItemDraft.fromJson(
        draft.toJson(),
        memberGender: 2,
        memberBirthDate: '1985-01-01',
        now: now,
      );
      expect(restored.metric?.code, 'HGB');
      expect(restored.metricId, '1');
      expect(restored.refsAuto, isTrue);
      expect(restored.valueText, '100');
      expect(restored.flag, RecordFlags.low);
      expect(restored.effectiveReference.display, '115–150');
    });

    test('applyEdit 修改名称/单位/参考范围；自动范围只改上下限时丢弃旧说明文字', () {
      final draft = draftFromHgb()..valueText = '100';
      draft.applyEdit(
        name: '血红蛋白测定',
        unit: 'g/dL',
        refMin: 90,
        refMax: 110,
        refText: '90–110',
      );
      expect(draft.name, '血红蛋白测定');
      expect(draft.unit, 'g/dL');
      expect(draft.refsAuto, isFalse);
      expect(draft.flag, RecordFlags.normal);

      final auto = draftFromHgb()..valueText = '100';
      auto.applyEdit(
        name: '血红蛋白',
        unit: 'g/L',
        refMin: 90,
        refMax: 110,
        refText: '115–150',
      );
      expect(auto.refsAuto, isFalse);
      expect(auto.refText, isNull);
      expect(auto.effectiveReference.display, '90–110');
      expect(auto.flag, RecordFlags.normal);
    });

    test('无标准指标的草稿自动关闭 refsAuto', () {
      final json = {
        'metric': null,
        'name': '自定义',
        'refsAuto': true,
      };
      final draft = RecordItemDraft.fromJson(
        json,
        memberGender: 2,
        memberBirthDate: '1985-01-01',
      );
      expect(draft.refsAuto, isFalse);
    });
  });
}
