import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/ocr_task.dart';

/// 文件上传与识别任务接口（设计文档 4.8：/files/* 与 /ocr/tasks）。
class OcrRepository {
  OcrRepository({required this.apiClient, Dio? uploadDio})
      : _uploadDio = uploadDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                sendTimeout: const Duration(seconds: 60),
                receiveTimeout: const Duration(seconds: 30),
              ),
            );

  final ApiClient apiClient;

  /// 专用于向对象存储预签名 URL 直传：不能带应用鉴权头
  final Dio _uploadDio;

  Future<UploadTicket> requestUploadTicket(
    String memberId, {
    required String fileName,
    String? mime,
    required int sizeBytes,
  }) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/files/upload-ticket',
        data: <String, dynamic>{
          'member_id': memberId,
          'file_name': fileName,
          'mime': ?mime,
          'size_bytes': sizeBytes,
        },
      );
      return UploadTicket.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 将文件字节直传到对象存储预签名 URL（进度回调用于界面显示）
  Future<void> uploadToPresignedUrl(
    String uploadUrl,
    Uint8List bytes, {
    required String mime,
    void Function(int sent, int total)? onProgress,
  }) async {
    try {
      await _uploadDio.put<void>(
        uploadUrl,
        data: bytes,
        options: Options(
          headers: <String, dynamic>{
            Headers.contentTypeHeader: mime,
            Headers.contentLengthHeader: bytes.length,
          },
        ),
        onSendProgress: onProgress,
      );
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<UploadedFile> completeUpload(
    String memberId,
    String ossKey,
  ) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/files/complete',
        data: <String, dynamic>{
          'member_id': memberId,
          'oss_key': ossKey,
        },
      );
      return UploadedFile.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<OcrTask> createTask({
    required String memberId,
    required List<String> fileIds,
    required int recordType,
  }) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/ocr/tasks',
        data: <String, dynamic>{
          'member_id': memberId,
          'file_ids': fileIds,
          'record_type': recordType,
        },
      );
      return OcrTask.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<OcrTask> fetchTask(String taskId) async {
    try {
      final response =
          await apiClient.dio.get<Object?>('/ocr/tasks/$taskId');
      return OcrTask.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }
}

final Provider<OcrRepository> ocrRepositoryProvider = Provider<OcrRepository>(
  (ref) => OcrRepository(apiClient: ref.watch(apiClientProvider)),
);
