// 识别任务相关模型（与后端 files / ocr/tasks 返回结构一致）。

class OcrRecordTypes {
  const OcrRecordTypes._();

  static const int checkup = 1;
  static const int visit = 2;

  static const List<int> all = [checkup, visit];

  static String label(int type) {
    switch (type) {
      case visit:
        return '就诊记录';
      case checkup:
      default:
        return '体检报告';
    }
  }
}

class OcrStatuses {
  const OcrStatuses._();

  static const int pending = 0;
  static const int processing = 1;
  static const int success = 2;
  static const int failed = 3;
}

/// 置信度低于该阈值时确认页高亮提示核对
const double ocrLowConfidenceThreshold = 0.85;

/// 单个上传文件大小上限（与后端一致）
const int ocrMaxUploadBytes = 10 * 1024 * 1024;

class UploadTicket {
  const UploadTicket({
    required this.ossKey,
    required this.uploadUrl,
    required this.method,
    required this.mime,
    required this.expiresInSeconds,
    required this.maxSizeBytes,
  });

  final String ossKey;
  final String uploadUrl;
  final String method;
  final String mime;
  final int expiresInSeconds;
  final int maxSizeBytes;

  factory UploadTicket.fromJson(Map<String, dynamic> json) => UploadTicket(
        ossKey: json['ossKey'] as String? ?? '',
        uploadUrl: json['uploadUrl'] as String? ?? '',
        method: json['method'] as String? ?? 'PUT',
        mime: json['mime'] as String? ?? '',
        expiresInSeconds: (json['expiresInSeconds'] as num?)?.toInt() ?? 900,
        maxSizeBytes: (json['maxSizeBytes'] as num?)?.toInt() ??
            ocrMaxUploadBytes,
      );
}

class UploadedFile {
  const UploadedFile({
    required this.id,
    required this.ossKey,
    required this.mime,
    required this.sizeBytes,
    required this.sha256,
  });

  final String id;
  final String ossKey;
  final String mime;
  final int sizeBytes;
  final String sha256;

  factory UploadedFile.fromJson(Map<String, dynamic> json) => UploadedFile(
        id: json['id'].toString(),
        ossKey: json['ossKey'] as String? ?? '',
        mime: json['mime'] as String? ?? '',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        sha256: json['sha256'] as String? ?? '',
      );
}

class OcrResultItem {
  const OcrResultItem({
    this.metricId,
    this.rawName,
    required this.name,
    this.category,
    this.valueNum,
    this.valueText,
    this.unit,
    this.refMin,
    this.refMax,
    this.refText,
    this.flag,
    this.confidence = 0.5,
  });

  final String? metricId;
  final String? rawName;
  final String name;
  final String? category;
  final double? valueNum;
  final String? valueText;
  final String? unit;
  final double? refMin;
  final double? refMax;
  final String? refText;
  final int? flag;
  final double confidence;

  bool get isLowConfidence => confidence < ocrLowConfidenceThreshold;

  factory OcrResultItem.fromJson(Map<String, dynamic> json) => OcrResultItem(
        metricId: json['metricId']?.toString(),
        rawName: json['rawName'] as String?,
        name: json['name'] as String? ?? '',
        category: json['category'] as String?,
        valueNum: (json['valueNum'] as num?)?.toDouble(),
        valueText: json['valueText'] as String?,
        unit: json['unit'] as String?,
        refMin: (json['refMin'] as num?)?.toDouble(),
        refMax: (json['refMax'] as num?)?.toDouble(),
        refText: json['refText'] as String?,
        flag: (json['flag'] as num?)?.toInt(),
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.5,
      );
}

class OcrTaskResult {
  const OcrTaskResult({
    required this.recordType,
    this.title,
    this.occurredAt,
    this.facility,
    this.department,
    this.doctor,
    this.diagnosis,
    this.notes,
    this.extra,
    this.fieldConfidence = const {},
    this.items = const [],
  });

  final int recordType;
  final String? title;
  final String? occurredAt;
  final String? facility;
  final String? department;
  final String? doctor;
  final String? diagnosis;
  final String? notes;
  final Map<String, dynamic>? extra;
  final Map<String, double> fieldConfidence;
  final List<OcrResultItem> items;

  double confidenceOf(String field, {double fallback = 0.5}) =>
      fieldConfidence[field] ?? fallback;

  bool isLowConfidence(String field) =>
      confidenceOf(field) < ocrLowConfidenceThreshold;

  String? extraString(String key) {
    final value = extra?[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return null;
  }

  factory OcrTaskResult.fromJson(Map<String, dynamic> json) => OcrTaskResult(
        recordType: (json['recordType'] as num?)?.toInt() ?? 1,
        title: json['title'] as String?,
        occurredAt: json['occurredAt'] as String?,
        facility: json['facility'] as String?,
        department: json['department'] as String?,
        doctor: json['doctor'] as String?,
        diagnosis: json['diagnosis'] as String?,
        notes: json['notes'] as String?,
        extra: json['extra'] is Map
            ? Map<String, dynamic>.from(json['extra'] as Map)
            : null,
        fieldConfidence: _parseConfidence(json['fieldConfidence']),
        items: (json['items'] as List?)
                ?.whereType<Map>()
                .map((e) => OcrResultItem.fromJson(Map<String, dynamic>.from(e)))
                .toList(growable: false) ??
            const [],
      );

  static Map<String, double> _parseConfidence(Object? raw) {
    if (raw is! Map) return const {};
    final result = <String, double>{};
    raw.forEach((key, value) {
      if (value is num) result[key.toString()] = value.toDouble();
    });
    return result;
  }
}

class OcrTask {
  const OcrTask({
    required this.id,
    required this.memberId,
    this.recordType,
    required this.status,
    this.result,
    this.error,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String memberId;
  final int? recordType;
  final int status;
  final OcrTaskResult? result;
  final String? error;
  final String? createdAt;
  final String? updatedAt;

  bool get isSuccess => status == OcrStatuses.success;
  bool get isFailed => status == OcrStatuses.failed;

  factory OcrTask.fromJson(Map<String, dynamic> json) => OcrTask(
        id: json['id'].toString(),
        memberId: json['memberId'].toString(),
        recordType: (json['recordType'] as num?)?.toInt(),
        status: (json['status'] as num?)?.toInt() ?? OcrStatuses.pending,
        result: json['result'] is Map
            ? OcrTaskResult.fromJson(
                Map<String, dynamic>.from(json['result'] as Map),
              )
            : null,
        error: json['error'] as String?,
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}
