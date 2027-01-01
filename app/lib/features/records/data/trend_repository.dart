import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/trend.dart';

/// 指标趋势接口（设计文档 4.8：GET /members/:id/metrics/:code/series 等）。
class TrendRepository {
  TrendRepository({required this.apiClient});

  final ApiClient apiClient;

  /// 有数据的可画趋势指标列表。
  Future<List<TrendMetricSummary>> fetchTrendMetrics(String memberId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/members/$memberId/metrics/trends',
      );
      return apiDataList(response.data).map(TrendMetricSummary.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 某指标时间序列（单位已统一、按时间升序、带参考区间）。
  Future<TrendSeries> fetchSeries(String memberId, String code) async {
    try {
      final encoded = Uri.encodeComponent(code);
      final response = await apiClient.dio.get<Object?>(
        '/members/$memberId/metrics/$encoded/series',
      );
      return TrendSeries.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<TrendRepository> trendRepositoryProvider =
    Provider<TrendRepository>(
  (ref) => TrendRepository(apiClient: ref.watch(apiClientProvider)),
);

final trendMetricsProvider = FutureProvider.autoDispose
    .family<List<TrendMetricSummary>, String>((ref, memberId) {
  return ref.watch(trendRepositoryProvider).fetchTrendMetrics(memberId);
});

final trendSeriesProvider = FutureProvider.autoDispose
    .family<TrendSeries, ({String memberId, String code})>((ref, arg) {
  return ref
      .watch(trendRepositoryProvider)
      .fetchSeries(arg.memberId, arg.code);
});
