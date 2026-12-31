import 'package:dio/dio.dart';

/// 统一的接口异常：向后端错误格式 `{ code, message, statusCode }` 对齐。
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  final String code;
  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  factory ApiException.fromDioException(DioException error) {
    final response = error.response;
    if (response != null) {
      final data = response.data;
      if (data is Map) {
        final code = data['code'];
        final message = data['message'];
        return ApiException(
          code: code is String ? code : 'HTTP_${response.statusCode ?? 0}',
          message: message is String && message.isNotEmpty
              ? message
              : '请求失败，请稍后重试',
          statusCode: response.statusCode,
        );
      }
      return ApiException(
        code: 'HTTP_${response.statusCode ?? 0}',
        message: '请求失败，请稍后重试',
        statusCode: response.statusCode,
      );
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException(
          code: 'NETWORK_TIMEOUT',
          message: '网络超时，请稍后重试',
        );
      case DioExceptionType.connectionError:
        return const ApiException(
          code: 'NETWORK_ERROR',
          message: '网络连接失败，请检查网络后重试',
        );
      default:
        return const ApiException(
          code: 'NETWORK_ERROR',
          message: '网络异常，请稍后重试',
        );
    }
  }

  @override
  String toString() => 'ApiException($code, $statusCode): $message';
}
