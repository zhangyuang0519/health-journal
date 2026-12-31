import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/health_item.dart';

/// 健康档案项接口（设计文档 4.8：/members/:id/health-items）。
class HealthItemsRepository {
  HealthItemsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<HealthItem>> fetchHealthItems(String memberId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/members/$memberId/health-items',
      );
      return apiDataList(response.data).map(HealthItem.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthItem> createHealthItem(
    String memberId, {
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    int status = 1,
    String? notedAt,
  }) async {
    try {
      final payload = <String, dynamic>{
        'type': type,
        'name': name,
        'detail': ?(detail == null || detail.isEmpty ? null : detail),
        'status': status,
        'notedAt': ?notedAt,
      };
      final response = await apiClient.dio.post<Object?>(
        '/members/$memberId/health-items',
        data: payload,
      );
      return HealthItem.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<HealthItem> updateHealthItem(
    String memberId,
    String itemId, {
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    required int status,
    String? notedAt,
  }) async {
    try {
      final payload = <String, dynamic>{
        'type': type,
        'name': name,
        'detail': detail == null || detail.isEmpty ? null : detail,
        'status': status,
        'notedAt': notedAt,
      };
      final response = await apiClient.dio.put<Object?>(
        '/members/$memberId/health-items/$itemId',
        data: payload,
      );
      return HealthItem.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> deleteHealthItem(String memberId, String itemId) async {
    try {
      await apiClient.dio.delete<Object?>(
        '/members/$memberId/health-items/$itemId',
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<HealthItemsRepository> healthItemsRepositoryProvider =
    Provider<HealthItemsRepository>(
  (ref) => HealthItemsRepository(apiClient: ref.watch(apiClientProvider)),
);
