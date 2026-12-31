import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/member.dart';

/// 成员与当前成员接口（设计文档 4.8 / 3.2）。
class MembersRepository {
  MembersRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<Member>> fetchMembers() async {
    try {
      final response = await apiClient.dio.get<Object?>('/members');
      return apiDataList(response.data).map(Member.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<Member> createMember({
    required String name,
    String? relation,
    int? gender,
    String? birthDate,
    double? heightCm,
    double? weightKg,
    int? bloodType,
    bool? isManaged,
    EmergencyContact? emergencyContact,
    bool guardianConfirmed = false,
  }) async {
    try {
      final payload = <String, dynamic>{
        'name': name,
        'relation': ?relation,
        'gender': ?gender,
        'birthDate': ?birthDate,
        'heightCm': ?heightCm,
        'weightKg': ?weightKg,
        'bloodType': ?bloodType,
        'isManaged': ?isManaged,
        'emergencyContact': ?emergencyContact?.toJson(),
        if (guardianConfirmed) 'guardianConfirmed': true,
      };
      final response = await apiClient.dio.post<Object?>(
        '/members',
        data: payload,
      );
      return Member.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 编辑成员完整档案：显式发送全部字段（空值传 null 用于清空）。
  Future<Member> updateMember({
    required String id,
    required String name,
    String? relation,
    int gender = 0,
    String? birthDate,
    double? heightCm,
    double? weightKg,
    int? bloodType,
    bool isManaged = false,
    EmergencyContact? emergencyContact,
    bool guardianConfirmed = false,
  }) async {
    try {
      final payload = <String, dynamic>{
        'name': name,
        'relation': relation ?? '',
        'gender': gender,
        'birthDate': birthDate,
        'heightCm': heightCm,
        'weightKg': weightKg,
        'bloodType': bloodType,
        'isManaged': isManaged,
        'emergencyContact': emergencyContact?.toJson(),
        if (guardianConfirmed) 'guardianConfirmed': true,
      };
      final response = await apiClient.dio.put<Object?>(
        '/members/$id',
        data: payload,
      );
      return Member.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> deleteMember(String id) async {
    try {
      await apiClient.dio.delete<Object?>('/members/$id');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 切换当前成员（服务端保存，每个账号各自维护）。
  Future<void> setCurrentMember(String memberId) async {
    try {
      await apiClient.dio.put<Object?>(
        '/me/current-member',
        data: {'memberId': memberId},
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<MembersRepository> membersRepositoryProvider =
    Provider<MembersRepository>(
  (ref) => MembersRepository(apiClient: ref.watch(apiClientProvider)),
);
