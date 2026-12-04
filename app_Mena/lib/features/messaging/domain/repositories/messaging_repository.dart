import '../models/chat_models.dart';

/// Repository contract for multi-tier branch group messaging and circulars.
abstract class MessagingRepository {
  Future<List<ChatThread>> getThreads({int? storeId});

  Future<List<ChatMessage>> getMessages(int threadId);

  Future<ChatMessage> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
  });

  Future<List<ChatMessage>> postCircular({
    required String body,
    int? storeId,
  });

  Future<void> markThreadRead(int threadId);
}
