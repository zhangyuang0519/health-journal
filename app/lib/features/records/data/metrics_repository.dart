import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/metric.dart';

/// 标准指标词典接口（GET /metrics?q=&limit=）。
class MetricsRepository {
  MetricsRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<Metric>> searchMetrics(String query, {int limit = 20}) async {
    try {
      final trimmed = query.trim();
      final response = await apiClient.dio.get<Object?>(
        '/metrics',
        queryParameters: <String, dynamic>{
          'q': ?(trimmed.isEmpty ? null : trimmed),
          'limit': limit,
        },
      );
      return apiDataList(response.data).map(Metric.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 按编码精确查找标准指标（日常测量快捷项用，如 SBP / DBP / GLU）。
  Future<Metric?> findByCode(String code) async {
    final results = await searchMetrics(code, limit: 20);
    for (final metric in results) {
      if (metric.code == code) return metric;
    }
    return null;
  }
}

final Provider<MetricsRepository> metricsRepositoryProvider =
    Provider<MetricsRepository>(
  (ref) => MetricsRepository(apiClient: ref.watch(apiClientProvider)),
);
