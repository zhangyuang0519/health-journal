/// AI 会话（归属于成员；家庭内账号可见）。
class Conversation {
  const Conversation({
    required this.id,
    required this.memberId,
    this.title,
    this.lastMessageAt,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String memberId;
  final String? title;
  final String? lastMessageAt;
  final String? createdAt;
  final String? updatedAt;

  String get displayTitle {
    final value = title?.trim();
    return (value == null || value.isEmpty) ? '新对话' : value;
  }

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        id: json['id'].toString(),
        memberId: json['memberId'].toString(),
        title: json['title'] as String?,
        lastMessageAt: json['lastMessageAt'] as String?,
        createdAt: json['createdAt'] as String?,
        updatedAt: json['updatedAt'] as String?,
      );
}
