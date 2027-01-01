import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/record.dart';

/// 健康记录接口（设计文档 4.8：/records）。
class RecordsRepository {
  RecordsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<HealthRecord>> fetchRecords(
    String memberId, {
    int? type,
    String? from,
    String? to,
  }) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/records',
        queryParameters: <String, dynamic>{
          'member_id': memberId,
          'type': ?type,
          'from': ?from,
          'to': ?to,
        },
      );
      return apiDataList(response.data).map(HealthRecord.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthRecord> fetchRecord(String recordId) async {
    try {
      final response = await apiClient.dio.get<Object?>('/records/$recordId');
      return HealthRecord.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthRecord> createRecord({
    required String memberId,
    required int type,
    String? title,
    required String occurredAt,
    String? facility,
    String? department,
    String? doctor,
    String? diagnosis,
    String? notes,
    int? source,
    Map<String, dynamic>? extra,
    List<Map<String, dynamic>>? items,
  }) async {
    try {
      final payload = <String, dynamic>{
        'member_id': memberId,
        'type': type,
        'occurredAt': occurredAt,
        'title': ?_nonEmpty(title),
        'facility': ?_nonEmpty(facility),
        'department': ?_nonEmpty(department),
        'doctor': ?_nonEmpty(doctor),
        'diagnosis': ?_nonEmpty(diagnosis),
        'notes': ?_nonEmpty(notes),
        'source': ?source,
        'extra': ?(extra == null || extra.isEmpty ? null : extra),
        'items': ?(items == null || items.isEmpty ? null : items),
      };
      final response = await apiClient.dio.post<Object?>(
        '/records',
        data: payload,
      );
      return HealthRecord.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthRecord> updateRecord(
    String recordId,
    Map<String, dynamic> payload,
  ) async {
    try {
      final response = await apiClient.dio.put<Object?>(
        '/records/$recordId',
        data: payload,
      );
      return HealthRecord.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> deleteRecord(String recordId) async {
    try {
      await apiClient.dio.delete<Object?>('/records/$recordId');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<RecordItem> addRecordItem(
    String recordId,
    Map<String, dynamic> item,
  ) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/records/$recordId/items',
        data: item,
      );
      return RecordItem.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthRecord> confirmRecord(String recordId) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/records/$recordId/confirm',
      );
      return HealthRecord.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

final Provider<RecordsRepository> recordsRepositoryProvider =
    Provider<RecordsRepository>(
  (ref) => RecordsRepository(apiClient: ref.watch(apiClientProvider)),
);
