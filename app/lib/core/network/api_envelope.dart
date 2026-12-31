import 'api_exception.dart';

/// 后端成功响应统一包一层：`{ code: 'OK', data: ... }`。
/// 取出 `data` 原值；非 OK 响应抛出 [ApiException]。
Object? apiData(Object? responseData) {
  if (responseData is Map) {
    final code = responseData['code'];
    if (code == 'OK') {
      return responseData['data'];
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

/// 取出 `data` 并转为 Map；非 OK 响应抛出 [ApiException]。
Map<String, dynamic> apiDataMap(Object? responseData) {
  final data = apiData(responseData);
  if (data is Map) {
    return Map<String, dynamic>.from(data);
  }
  if (data == null) {
    return const <String, dynamic>{};
  }
  throw const ApiException(code: 'INVALID_RESPONSE', message: '服务返回数据格式异常');
}

/// 取出 `data` 并转为列表（每项为 Map）；非 OK 响应抛出 [ApiException]。
List<Map<String, dynamic>> apiDataList(Object? responseData) {
  final data = apiData(responseData);
  if (data is List) {
    return data
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
  if (data == null) {
    return const <Map<String, dynamic>>[];
  }
  throw const ApiException(code: 'INVALID_RESPONSE', message: '服务返回数据格式异常');
}
