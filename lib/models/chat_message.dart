class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.sender,
    required this.channel,
    required this.text,
    this.image,
    required this.time,
    this.status = MessageStatus.sent,
    this.uncertain = false,
  });
  final String id, sender, channel, text;
  final String? image;
  final DateTime time;
  final MessageStatus status;
  final bool uncertain;
  factory ChatMessage.fromJson(
    Map<String, dynamic> j, {
    String defaultChannel = '',
  }) {
    final data = (j['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final t = data['Text'] as Map?;
    final i = data['Image'] as Map?;
    final rawTime = j['time'];
    final number = rawTime is num
        ? rawTime.toInt()
        : int.tryParse('$rawTime') ?? 0;
    return ChatMessage(
      id: '${j['id'] ?? ''}',
      sender: '${j['from'] ?? ''}',
      channel: '${j['to'] ?? defaultChannel}',
      text: '${t?['text'] ?? ''}',
      image: i?['link']?.toString(),
      time: DateTime.fromMillisecondsSinceEpoch(
        number < 100000000000 ? number * 1000 : number,
      ),
    );
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'from': sender,
    'to': channel,
    'time': time.millisecondsSinceEpoch,
    'data': image == null
        ? {
            'Text': {'text': text},
          }
        : {
            'Image': {'link': image},
          },
  };

  ChatMessage copyWith({
    String? text,
    String? id,
    MessageStatus? status,
    bool? uncertain,
  }) => ChatMessage(
    id: id ?? this.id,
    sender: sender,
    channel: channel,
    text: text ?? this.text,
    image: image,
    time: time,
    status: status ?? this.status,
    uncertain: uncertain ?? this.uncertain,
  );
}

enum MessageStatus { queued, sending, sent, failed }
