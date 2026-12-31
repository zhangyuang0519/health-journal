import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/auth_models.dart';

class AuthRepository {
  AuthRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<SendSmsResult> sendSmsCode(String phone) async {
    try {
      final response = await apiClient.authDio.post<Object?>(
        '/auth/sms/send',
        data: {'phone': phone},
      );
      return SendSmsResult.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<LoginResult> verifySmsCode({
    required String phone,
    required String code,
  }) async {
    try {
      final response = await apiClient.authDio.post<Object?>(
        '/auth/sms/verify',
        data: {'phone': phone, 'code': code},
      );
      return LoginResult.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 获取当前登录用户（自动附带 Access Token，401 时自动刷新重试）。
  Future<AppUser> fetchMe() async {
    try {
      final response = await apiClient.dio.get<Object?>('/me');
      return AppUser.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 作废 refreshToken（退出登录）。
  Future<void> revokeRefreshToken(String refreshToken) async {
    try {
      await apiClient.authDio.post<Object?>(
        '/auth/logout',
        data: {'refreshToken': refreshToken},
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<AuthRepository> authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(apiClient: ref.watch(apiClientProvider)),
);
