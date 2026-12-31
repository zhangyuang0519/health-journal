import 'api_exception.dart';

/// 后端成功响应统一包一层：`{ code: 'OK', data: ... }`。
/// 取出 `data` 并转为 Map；非 OK 响应抛出 [ApiException]。
Map<String, dynamic> apiDataMap(Object? responseData) {
  if (responseData is Map) {
    final code = responseData['code'];
    final data = responseData['data'];
    if (code == 'OK') {
      if (data is Map) {
        return Map<String, dynamic>.from(data);
      }
      return const <String, dynamic>{};
    }
    throw ApiException(
      code: code is String ? code : 'UNKNOWN_ERROR',
      message: responseData['message'] is String
          ? responseData['message'] as String
          : '请求失败，请稍后重试',
    );
  }
  throw const ApiException(code: 'INVALID_RESPONSE', message: '服务返回数据格式异常');
}
