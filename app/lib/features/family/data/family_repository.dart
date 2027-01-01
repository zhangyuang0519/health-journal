import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/family_models.dart';

/// 家庭管理接口（设计文档 4.8：/families）。
class FamilyRepository {
  FamilyRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<FamilyInfo> fetchCurrent() async {
    try {
      final response = await apiClient.dio.get<Object?>('/families/current');
      return FamilyInfo.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<List<FamilyUser>> fetchUsers() async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/families/current/users',
      );
      return apiDataList(response.data).map(FamilyUser.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 生成/重置 6 位邀请码（7 天有效）。
  Future<void> generateInviteCode() async {
    try {
      await apiClient.dio.post<Object?>('/families/current/invite-code');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 凭邀请码加入其他家庭（角色为管理者）。
  Future<void> joinFamily(String inviteCode) async {
    try {
      await apiClient.dio.post<Object?>(
        '/families/join',
        data: {'inviteCode': inviteCode},
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> removeUser(String userId) async {
    try {
      await apiClient.dio.delete<Object?>(
        '/families/current/users/$userId',
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> transferOwner(String userId) async {
    try {
      await apiClient.dio.post<Object?>(
        '/families/current/transfer',
        data: {'userId': userId},
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> requestDissolve() async {
    try {
      await apiClient.dio.post<Object?>('/families/current/dissolve');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> cancelDissolve() async {
    try {
      await apiClient.dio.post<Object?>('/families/current/dissolve/cancel');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<FamilyRepository> familyRepositoryProvider =
    Provider<FamilyRepository>(
  (ref) => FamilyRepository(apiClient: ref.watch(apiClientProvider)),
);
