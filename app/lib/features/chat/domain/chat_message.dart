/// 会话消息（role：1 用户 / 2 助手）。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    this.createdAt,
    this.intent,
    this.isOffTopic = false,
    this.model,
    this.promptTokens,
    this.completionTokens,
    this.latencyMs,
    this.redFlagHit = false,
    this.quickReplies = const <String>[],
  });

  final String id;
  final int role;
  final String content;
  final String? createdAt;
  final int? intent;
  final bool isOffTopic;
  final String? model;
  final int? promptTokens;
  final int? completionTokens;
  final int? latencyMs;
  final bool redFlagHit;

  /// 偏题固定话术（当日第 4 次起）附带的健康问题快捷卡片
  final List<String> quickReplies;

  bool get isUser => role == 1;
  bool get isAssistant => role == 2;

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'].toString(),
        role: (json['role'] as num).toInt(),
        content: json['content'] as String? ?? '',
        createdAt: json['createdAt'] as String?,
        intent: (json['intent'] as num?)?.toInt(),
        isOffTopic: json['isOffTopic'] == true,
        model: json['model'] as String?,
        promptTokens: (json['promptTokens'] as num?)?.toInt(),
        completionTokens: (json['completionTokens'] as num?)?.toInt(),
        latencyMs: (json['latencyMs'] as num?)?.toInt(),
        redFlagHit: json['redFlagHit'] == true,
        quickReplies:
            (json['quickReplies'] as List<dynamic>?)
                    ?.whereType<String>()
                    .toList(growable: false) ??
                const <String>[],
      );
}
