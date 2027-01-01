import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/records/data/ocr_repository.dart';
import 'package:health_journal/features/records/domain/ocr_task.dart';

import '../../helpers/fakes.dart';

void main() {
  group('OcrRepository', () {
    test('requestUploadTicket 提交成员/文件名/MIME/大小并解析凭证', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/files/upload-ticket');
          expect(jsonDecode(body!), {
            'member_id': '1',
            'file_name': 'report.pdf',
            'mime': 'application/pdf',
            'size_bytes': 123,
          });
          return jsonResponse(201, {
            'code': 'OK',
            'data': {
              'ossKey': 'uploads/3/1/a.pdf',
              'uploadUrl': 'http://minio:9000/bucket/uploads/3/1/a.pdf?sig=1',
              'method': 'PUT',
              'mime': 'application/pdf',
              'expiresInSeconds': 900,
              'maxSizeBytes': 10485760,
            },
          });
        },
      );
      final repository = OcrRepository(apiClient: client);

      final ticket = await repository.requestUploadTicket(
        '1',
        fileName: 'report.pdf',
        mime: 'application/pdf',
        sizeBytes: 123,
      );

      expect(ticket.ossKey, 'uploads/3/1/a.pdf');
      expect(ticket.uploadUrl, contains('sig=1'));
      expect(ticket.method, 'PUT');
      expect(ticket.mime, 'application/pdf');
      expect(ticket.expiresInSeconds, 900);
      expect(ticket.maxSizeBytes, 10485760);
    });

    test('uploadToPresignedUrl 用独立 Dio 直传 PUT 字节与 Content-Type', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) => jsonResponse(500, {'code': 'X'}),
      );
      final uploadDio = createDioWithAdapter((options, body) {
        expect(options.method, 'PUT');
        expect(options.uri.toString(), 'http://upload.local/put?sig=abc');
        expect(options.headers[Headers.contentTypeHeader], 'application/pdf');
        expect(body, 'hello-pdf');
        expect(options.headers['Authorization'], isNull);
        return ResponseBody.fromString('', 200);
      });
      final repository = OcrRepository(apiClient: client, uploadDio: uploadDio);
      final bytes = Uint8List.fromList(utf8.encode('hello-pdf'));
      final progress = <int>[];

      await repository.uploadToPresignedUrl(
        'http://upload.local/put?sig=abc',
        bytes,
        mime: 'application/pdf',
        onProgress: (sent, total) => progress.add(sent),
      );

      expect(progress, isNotEmpty);
      expect(progress.last, bytes.length);
    });

    test('completeUpload 提交成员与 ossKey 并解析文件元数据', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/files/complete');
          expect(jsonDecode(body!), {
            'member_id': '1',
            'oss_key': 'uploads/3/1/a.pdf',
          });
          return jsonResponse(201, {
            'code': 'OK',
            'data': {
              'id': '31',
              'ossKey': 'uploads/3/1/a.pdf',
              'mime': 'application/pdf',
              'sizeBytes': 1234,
              'sha256': 'abc123',
              'createdAt': '2026-06-01T00:00:00.000Z',
            },
          });
        },
      );
      final repository = OcrRepository(apiClient: client);

      final file = await repository.completeUpload('1', 'uploads/3/1/a.pdf');

      expect(file.id, '31');
      expect(file.sizeBytes, 1234);
      expect(file.sha256, 'abc123');
    });

    test('createTask / fetchTask 请求路径与结果解析', () async {
      var step = 0;
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          step++;
          if (step == 1) {
            expect(options.method, 'POST');
            expect(options.path, '/ocr/tasks');
            expect(jsonDecode(body!), {
              'member_id': '1',
              'file_ids': ['31'],
              'record_type': 1,
            });
            return jsonResponse(201, {
              'code': 'OK',
              'data': {
                'id': '88',
                'memberId': '1',
                'recordType': 1,
                'status': 0,
                'result': null,
                'error': null,
              },
            });
          }
          expect(options.method, 'GET');
          expect(options.path, '/ocr/tasks/88');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {
              'id': '88',
              'memberId': '1',
              'recordType': 1,
              'status': 2,
              'result': {
                'recordType': 1,
                'title': '体检报告（示例）',
                'occurredAt': '2026-06-01',
                'fieldConfidence': {'title': 0.95, 'facility': 0.6},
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
            },
          });
        },
      );
      final repository = OcrRepository(apiClient: client);

      final created = await repository.createTask(
        memberId: '1',
        fileIds: ['31'],
        recordType: 1,
      );
      expect(created.id, '88');
      expect(created.status, OcrStatuses.pending);

      final task = await repository.fetchTask('88');
      expect(task.isSuccess, isTrue);
      final result = task.result!;
      expect(result.recordType, 1);
      expect(result.title, '体检报告（示例）');
      expect(result.isLowConfidence('title'), isFalse);
      expect(result.isLowConfidence('facility'), isTrue);
      // 缺省字段按 0.5 视为低置信度
      expect(result.confidenceOf('notes'), 0.5);
      expect(result.items.single.valueNum, 100);
      expect(result.items.single.flag, 2);
      expect(result.items.single.confidence, 0.92);
    });

    test('后端错误码映射为 ApiException', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) => jsonResponse(400, {
          'code': 'FILE_TOO_LARGE',
          'message': '单个文件不能超过 10MB',
        }),
      );
      final repository = OcrRepository(apiClient: client);

      await expectLater(
        repository.requestUploadTicket('1', fileName: 'a.pdf', sizeBytes: 1),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'FILE_TOO_LARGE'),
        ),
      );
    });
  });
}
