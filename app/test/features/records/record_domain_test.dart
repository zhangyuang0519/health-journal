import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/domain/metric.dart';
import 'package:health_journal/features/records/domain/record.dart';

Metric hgbMetric() => Metric.fromJson({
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
          'sex': 'male',
          'ageMin': 18,
          'ageMax': 150,
          'min': 130,
          'max': 175,
          'text': '130–175',
        },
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

HealthRecord record(
  int type, {
  String? title,
  String? facility,
  String? department,
  String? diagnosis,
  String? notes,
  Map<String, dynamic>? extra,
  List<RecordItem> items = const [],
}) =>
    HealthRecord(
      id: '1',
      memberId: '1',
      type: type,
      title: title,
      occurredAt: DateTime.utc(2026, 6, 1, 1, 30),
      facility: facility,
      department: department,
      diagnosis: diagnosis,
      notes: notes,
      extra: extra,
      items: items,
    );

void main() {
  group('computeRecordFlag', () {
    test('偏高 / 偏低 / 正常 / 无法判定', () {
      expect(computeRecordFlag(151, 115, 150), RecordFlags.high);
      expect(computeRecordFlag(114.9, 115, 150), RecordFlags.low);
      expect(computeRecordFlag(130, 115, 150), RecordFlags.normal);
      expect(computeRecordFlag(130, null, null), isNull);
      expect(computeRecordFlag(null, 115, 150), isNull);
      expect(computeRecordFlag(11, null, 10), RecordFlags.high);
      expect(computeRecordFlag(4.9, 5, null), RecordFlags.low);
    });
  });

  group('formatNumber / formatRecordOccurredAt', () {
    test('数值去掉多余 0，最多 4 位小数', () {
      expect(formatNumber(5), '5');
      expect(formatNumber(5.0), '5');
      expect(formatNumber(5.50), '5.5');
      expect(formatNumber(1.23456), '1.2346');
    });

    test('日期型记录只显示日期，带时间记录显示本地时间', () {
      expect(formatRecordOccurredAt(DateTime.utc(2026, 6, 1)), '2026-06-01');
      final local = DateTime(2026, 6, 1, 9, 30);
      expect(formatRecordOccurredAt(local), '2026-06-01 09:30');
    });
  });

  group('Metric.resolveRefRule', () {
    test('按性别与年龄选择规则', () {
      final metric = hgbMetric();
      final female = metric.resolveRefRule(
        gender: 2,
        birthDate: '1985-01-01',
        now: DateTime(2026, 6, 1),
      );
      expect(female?.min, 115);
      expect(female?.max, 150);

      final male = metric.resolveRefRule(
        gender: 1,
        birthDate: '1985-01-01',
        now: DateTime(2026, 6, 1),
      );
      expect(male?.min, 130);
    });

    test('年龄超范围/性别未知时匹配不到', () {
      final metric = hgbMetric();
      expect(
        metric.resolveRefRule(
          gender: 2,
          birthDate: '2020-01-01',
          now: DateTime(2026, 6, 1),
        ),
        isNull,
      );
      expect(
        metric.resolveRefRule(gender: 0, birthDate: null),
        isNull,
      );
    });

    test('toJson/fromJson 往返保留换算与参考范围', () {
      final metric = hgbMetric();
      final restored = Metric.fromJson(metric.toJson());
      expect(restored.code, 'HGB');
      expect(restored.conversions['g/dL'], 10);
      expect(restored.refRules, hasLength(2));
      expect(restored.refRules.first.toJson()['text'], '130–175');
    });
  });

  group('HealthRecord 展示字段', () {
    test('各类型标题与摘要', () {
      final checkup = record(
        RecordTypes.checkup,
        facility: '市一院',
        items: const [
          RecordItem(
            id: '1',
            name: '血红蛋白',
            valueNum: 100,
            unit: 'g/L',
            flag: RecordFlags.low,
          ),
          RecordItem(id: '2', name: '白细胞', valueNum: 5, unit: '10^9/L', flag: 0),
        ],
      );
      expect(checkup.displayTitle, '市一院 体检');
      expect(checkup.summary, '2 项指标 · 1 项异常');

      final visit = record(RecordTypes.visit, facility: '市一院', department: '心内科');
      expect(visit.displayTitle, '市一院 · 心内科');
      expect(record(RecordTypes.visit, diagnosis: '血压偏高').summary, '血压偏高');

      final revisit = record(
        RecordTypes.revisit,
        extra: {'remindAt': '2026-07-14'},
      );
      expect(revisit.displayTitle, '复诊提醒');
      expect(revisit.summary, '提醒日期 2026-07-14');

      final daily = record(
        RecordTypes.dailyMeasure,
        items: const [
          RecordItem(id: '1', name: '收缩压', valueNum: 135, unit: 'mmHg'),
          RecordItem(id: '2', name: '舒张压', valueNum: 85, unit: 'mmHg'),
        ],
      );
      expect(daily.summary, '收缩压 135 mmHg，舒张压 85 mmHg');

      final medication = record(
        RecordTypes.medication,
        extra: {'drugName': '氨氯地平', 'dose': '5mg', 'frequency': '每日一次'},
      );
      expect(medication.displayTitle, '氨氯地平');
      expect(medication.summary, '5mg · 每日一次');
      expect(record(RecordTypes.medication).displayTitle, '用药记录');
    });

    test('RecordItem 展示与 JSON 解析', () {
      final item = RecordItem.fromJson({
        'id': '11',
        'metricId': '1',
        'name': '血红蛋白',
        'valueNum': 100,
        'unit': 'g/L',
        'refMin': 115,
        'refMax': 150,
        'refText': '115–150',
        'flag': 2,
      });
      expect(item.valueDisplay, '100');
      expect(item.refDisplay, '115–150');
      expect(item.isAbnormal, isTrue);
      expect(item.flagLabel, '偏低');

      final text = RecordItem.fromJson({
        'id': '12',
        'name': '尿蛋白',
        'valueText': '阴性',
        'refText': '阴性',
        'flag': 0,
      });
      expect(text.valueDisplay, '阴性');
      expect(text.isAbnormal, isFalse);
      expect(
        const RecordItem(id: '1', name: 'X', refMin: 5).refDisplay,
        '>5',
      );
    });
  });
}
