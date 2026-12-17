/// États d'un message (identiques côté Android natif).
class St {
  static const queued = 0, sending = 1, sent = 2, delivered = 3, failed = 4, received = 5;
}

class Msg {
  final int id;
  final String threadKey, address, body;
  final int timestamp, status, durationMs;
  final bool outgoing, isMms, read;
  final String? mediaPath, mediaMime, replyPreview;
  final int? replyToId;

  const Msg({
    required this.id,
    required this.threadKey,
    required this.address,
    required this.body,
    required this.timestamp,
    required this.outgoing,
    required this.status,
    this.isMms = false,
    this.mediaPath,
    this.mediaMime,
    this.durationMs = 0,
    this.replyToId,
    this.replyPreview,
    this.read = true,
  });

  bool get isAudio => mediaMime?.startsWith('audio/') ?? false;
  bool get isImage => mediaMime?.startsWith('image/') ?? false;
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(timestamp);

  /// Texte court pour l'aperçu d'une réponse / de la liste.
  String get preview {
    if (body.trim().isNotEmpty) return body.replaceAll('\n', ' ');
    if (isAudio) return 'Message vocal';
    if (isImage) return 'Image';
    return '…';
  }

  factory Msg.fromMap(Map m) => Msg(
        id: (m['id'] as num).toInt(),
        threadKey: m['threadKey'] as String,
        address: m['address'] as String,
        body: (m['body'] as String?) ?? '',
        timestamp: (m['timestamp'] as num).toInt(),
        outgoing: m['outgoing'] as bool,
        status: (m['status'] as num).toInt(),
        isMms: (m['isMms'] as bool?) ?? false,
        mediaPath: m['mediaPath'] as String?,
        mediaMime: m['mediaMime'] as String?,
        durationMs: ((m['durationMs'] as num?) ?? 0).toInt(),
        replyToId: (m['replyToId'] as num?)?.toInt(),
        replyPreview: m['replyPreview'] as String?,
        read: (m['read'] as bool?) ?? true,
      );

  Map<String, dynamic> toMap() => {
        'id': id, 'threadKey': threadKey, 'address': address, 'body': body, 'timestamp': timestamp,
        'outgoing': outgoing, 'status': status, 'isMms': isMms, 'mediaPath': mediaPath,
        'mediaMime': mediaMime, 'durationMs': durationMs, 'replyToId': replyToId,
        'replyPreview': replyPreview, 'read': read,
      };
}

class Conversation {
  final Msg last;
  final String? name;
  final int unread;
  const Conversation(this.last, this.name, this.unread);

  String get key => last.threadKey;
  String get address => last.address;
  String get title => (name != null && name!.isNotEmpty) ? name! : address;
  bool get hasName => name != null && name!.isNotEmpty;

  factory Conversation.fromMap(Map m) =>
      Conversation(Msg.fromMap(m), m['name'] as String?, ((m['unread'] as num?) ?? 0).toInt());
}

class Reaction {
  final int messageId;
  final bool fromMe;
  final String emoji;
  const Reaction(this.messageId, this.fromMe, this.emoji);
  factory Reaction.fromMap(Map m) =>
      Reaction((m['messageId'] as num).toInt(), m['fromMe'] as bool, m['emoji'] as String);
}

class ContactHit {
  final String name, number;
  const ContactHit(this.name, this.number);
}
