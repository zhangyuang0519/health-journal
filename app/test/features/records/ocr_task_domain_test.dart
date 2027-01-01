import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/domain/ocr_task.dart';

void main() {
  group('OcrTask 模型', () {
    test('解析任务、结果、置信度与低置信度判定', () {
      final task = OcrTask.fromJson({
        'id': '88',
        'memberId': '1',
        'recordType': 2,
        'status': 2,
        'result': {
          'recordType': 2,
          'title': '就诊记录（示例）',
          'occurredAt': '2026-06-01',
          'facility': '示例医院',
          'department': '内科',
          'doctor': '张医生',
          'diagnosis': '上呼吸道感染',
          'notes': '遵医嘱',
          'extra': {'prescription': '示例药物', 'fee': '128'},
          'fieldConfidence': {
            'doctor': 0.66,
            'diagnosis': 0.81,
            'facility': 0.93,
          },
          'items': [
            {
              'metricId': '1',
              'rawName': '血红蛋白',
              'name': '血红蛋白',
              'category': '血常规',
              'valueNum': 100,
              'unit': 'g/L',
              'refMin': 115,
              'refMax': 150,
              'refText': '115–150',
              'flag': 2,
              'confidence': 0.92,
            },
          ],
        },
        'error': null,
      });

      expect(task.isSuccess, isTrue);
      expect(task.isFailed, isFalse);
      final result = task.result!;
      expect(result.recordType, 2);
      expect(result.extraString('prescription'), '示例药物');
      expect(result.extraString('fee'), '128');
      expect(result.isLowConfidence('doctor'), isTrue);
      expect(result.isLowConfidence('diagnosis'), isTrue);
      expect(result.isLowConfidence('facility'), isFalse);
      expect(result.isLowConfidence('notes'), isTrue); // 缺省按 0.5
      final item = result.items.single;
      expect(item.isLowConfidence, isFalse);
      expect(item.valueNum, 100);
      expect(item.flag, 2);
      expect(item.rawName, '血红蛋白');
    });

    test('失败任务与空结果', () {
      final failed = OcrTask.fromJson({
        'id': '89',
        'memberId': '1',
        'recordType': 1,
        'status': 3,
        'result': null,
        'error': '识别失败，请重试或手动录入',
      });
      expect(failed.isFailed, isTrue);
      expect(failed.isSuccess, isFalse);
      expect(failed.result, isNull);
      expect(failed.error, '识别失败，请重试或手动录入');
    });

    test('UploadTicket / UploadedFile 解析默认值', () {
      final ticket = UploadTicket.fromJson({
        'ossKey': 'uploads/3/1/a.pdf',
        'uploadUrl': 'http://upload',
      });
      expect(ticket.method, 'PUT');
      expect(ticket.maxSizeBytes, ocrMaxUploadBytes);
      expect(ticket.expiresInSeconds, 900);

      final file = UploadedFile.fromJson({
        'id': 31,
        'ossKey': 'uploads/3/1/a.pdf',
        'mime': 'application/pdf',
        'sizeBytes': 12,
        'sha256': 'abc',
      });
      expect(file.id, '31');
      expect(file.sizeBytes, 12);
    });
  });
}
