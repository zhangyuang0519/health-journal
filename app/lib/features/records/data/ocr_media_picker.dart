import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/ocr_task.dart';

/// 用户选中的待上传文件（已读入内存，≤10MB）
class PickedOcrFile {
  const PickedOcrFile({
    required this.bytes,
    required this.fileName,
    required this.mime,
  });

  final Uint8List bytes;
  final String fileName;
  final String mime;
}

/// 选择图片/文档的抽象，方便测试替换
abstract class OcrMediaPicker {
  /// fromCamera=true 拍照，false 从相册选图
  Future<PickedOcrFile?> pickImage({required bool fromCamera});

  /// 从手机本地文件选择 PDF / Word
  Future<PickedOcrFile?> pickDocument();
}

class DeviceOcrMediaPicker implements OcrMediaPicker {
  DeviceOcrMediaPicker({ImagePicker? imagePicker})
      : _imagePicker = imagePicker ?? ImagePicker();

  final ImagePicker _imagePicker;

  static const Map<String, String> _extensionMime = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'heic': 'image/heic',
    'heif': 'image/heif',
    'pdf': 'application/pdf',
    'doc': 'application/msword',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  };

  @override
  Future<PickedOcrFile?> pickImage({required bool fromCamera}) async {
    final XFile? file = await _imagePicker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 85,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final name = file.name.isNotEmpty ? file.name : 'photo.jpg';
    final mime = file.mimeType ?? mimeForFileName(name) ?? 'image/jpeg';
    return PickedOcrFile(bytes: bytes, fileName: name, mime: mime);
  }

  @override
  Future<PickedOcrFile?> pickDocument() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'doc', 'docx'],
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    final mime = mimeForFileName(file.name) ?? 'application/octet-stream';
    return PickedOcrFile(bytes: bytes, fileName: file.name, mime: mime);
  }

  static String? mimeForFileName(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return null;
    return _extensionMime[fileName.substring(dot + 1).toLowerCase()];
  }
}

final Provider<OcrMediaPicker> ocrMediaPickerProvider =
    Provider<OcrMediaPicker>((ref) => DeviceOcrMediaPicker());

/// 文件超过上限时的统一提示
bool isOcrFileTooLarge(int bytes) => bytes > ocrMaxUploadBytes;
