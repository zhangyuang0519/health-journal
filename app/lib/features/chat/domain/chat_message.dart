import 'chat_cards.dart';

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
    this.quickRecordCards = const <QuickRecordCard>[],
    this.profileProposals = const <ProfileProposal>[],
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

  /// 步骤 19：AI 回答附带的快捷记录卡片
  final List<QuickRecordCard> quickRecordCards;

  /// 步骤 19：AI 提议“记入档案”的待确认项
  final List<ProfileProposal> profileProposals;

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
        quickRecordCards: _parseQuickRecordCards(json['quickRecordCards']),
        profileProposals: _parseProfileProposals(json['profileProposals']),
      );
}

List<QuickRecordCard> _parseQuickRecordCards(Object? raw) {
  if (raw is! List) return const <QuickRecordCard>[];
  return raw
      .whereType<Map>()
      .map((item) => QuickRecordCard.fromJson(Map<String, dynamic>.from(item)))
      .where((card) => card.id.isNotEmpty && card.items.isNotEmpty)
      .toList(growable: false);
}

List<ProfileProposal> _parseProfileProposals(Object? raw) {
  if (raw is! List) return const <ProfileProposal>[];
  return raw
      .whereType<Map>()
      .map(
        (item) => ProfileProposal.fromJson(Map<String, dynamic>.from(item)),
      )
      .where((proposal) => proposal.id.isNotEmpty)
      .toList(growable: false);
}
