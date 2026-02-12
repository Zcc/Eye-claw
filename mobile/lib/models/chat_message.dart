class ChatMessage {
  final int? id;
  final int photoId;
  final bool isUser;
  final String text;
  final DateTime timestamp;

  ChatMessage({
    this.id,
    required this.photoId,
    required this.isUser,
    required this.text,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'photo_id': photoId,
      'is_user': isUser ? 1 : 0,
      'text': text,
      'timestamp': timestamp.millisecondsSinceEpoch,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    return ChatMessage(
      id: map['id'],
      photoId: map['photo_id'],
      isUser: map['is_user'] == 1,
      text: map['text'],
      timestamp: DateTime.fromMillisecondsSinceEpoch(map['timestamp']),
    );
  }
}
