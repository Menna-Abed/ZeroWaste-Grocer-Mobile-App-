/// Multi-tier branch group & private channel classification.
enum ChatGroupTier {
  master,
  managerAdmin,
  clerks,
  auditors,
}

/// Thread kind for branch group chats.
enum ChatThreadType {
  group,
}

/// Summary of a user participating in a branch group thread.
class ChatParticipantSummary {
  const ChatParticipantSummary({
    required this.userId,
    required this.name,
    required this.role,
    this.storeId,
  });

  final String userId;
  final String name;
  final String role;
  final int? storeId;
}

/// Single message inside a multi-tier branch group thread.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.senderName,
    required this.senderRole,
    required this.body,
    required this.createdAt,
    this.isCircular = false,
    this.isMine = false,
  });

  final int id;
  final int threadId;
  final String senderId;
  final String senderName;
  final String senderRole;
  final String body;
  final bool isCircular;
  final DateTime createdAt;
  final bool isMine;

  ChatMessage copyWith({
    int? id,
    int? threadId,
    String? senderId,
    String? senderName,
    String? senderRole,
    String? body,
    bool? isCircular,
    DateTime? createdAt,
    bool? isMine,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      threadId: threadId ?? this.threadId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderRole: senderRole ?? this.senderRole,
      body: body ?? this.body,
      isCircular: isCircular ?? this.isCircular,
      createdAt: createdAt ?? this.createdAt,
      isMine: isMine ?? this.isMine,
    );
  }
}

/// Branch-scoped multi-tier group thread listed in the user's Inbox.
class ChatThread {
  const ChatThread({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    this.groupKey,
    this.groupTier,
    this.storeId,
    this.storeName,
    this.unreadCount = 0,
    this.lastMessage,
    this.lastMessageSender,
    this.lastMessageAt,
    this.lastMessageIsCircular = false,
    this.participants = const [],
  });

  final int id;
  final ChatThreadType type;
  final String? groupKey;
  final ChatGroupTier? groupTier;
  final String title;
  final String subtitle;
  final int? storeId;
  final String? storeName;
  final int unreadCount;
  final String? lastMessage;
  final String? lastMessageSender;
  final DateTime? lastMessageAt;
  final bool lastMessageIsCircular;
  final List<ChatParticipantSummary> participants;

  ChatGroupTier get resolvedTier {
    if (groupTier != null) return groupTier!;
    final key = (groupKey ?? '').toLowerCase();
    if (key.endsWith('_admin_manager') || key.endsWith('_manageradmin')) {
      return ChatGroupTier.managerAdmin;
    }
    if (key.endsWith('_clerks')) return ChatGroupTier.clerks;
    if (key.endsWith('_auditors')) return ChatGroupTier.auditors;
    return ChatGroupTier.master;
  }

  bool get isMasterGroup => resolvedTier == ChatGroupTier.master;
  bool get isManagerAdminPrivate => resolvedTier == ChatGroupTier.managerAdmin;
  bool get isClerksGroup => resolvedTier == ChatGroupTier.clerks;
  bool get isAuditorsGroup => resolvedTier == ChatGroupTier.auditors;

  String get tierLabel {
    switch (resolvedTier) {
      case ChatGroupTier.master:
        return 'Master Group';
      case ChatGroupTier.managerAdmin:
        return 'Private Chat';
      case ChatGroupTier.clerks:
        return 'Clerks Group';
      case ChatGroupTier.auditors:
        return 'Auditors Group';
    }
  }

  ChatThread copyWith({
    int? id,
    ChatThreadType? type,
    String? groupKey,
    ChatGroupTier? groupTier,
    String? title,
    String? subtitle,
    int? storeId,
    String? storeName,
    int? unreadCount,
    String? lastMessage,
    String? lastMessageSender,
    DateTime? lastMessageAt,
    bool? lastMessageIsCircular,
    List<ChatParticipantSummary>? participants,
  }) {
    return ChatThread(
      id: id ?? this.id,
      type: type ?? this.type,
      groupKey: groupKey ?? this.groupKey,
      groupTier: groupTier ?? this.groupTier,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      storeId: storeId ?? this.storeId,
      storeName: storeName ?? this.storeName,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageSender: lastMessageSender ?? this.lastMessageSender,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      lastMessageIsCircular:
          lastMessageIsCircular ?? this.lastMessageIsCircular,
      participants: participants ?? this.participants,
    );
  }
}
