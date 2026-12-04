import '../../../features/auth/domain/models/app_user.dart';
import '../../../features/messaging/domain/models/chat_models.dart';
import '../mock_database.dart';

class MessagingMockDataSource {
  final MockDatabase _db = MockDatabase.instance;

  Future<List<ChatThread>> getThreads({int? storeId, AppUser? user}) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getChatThreads(storeId: storeId, user: user);
  }

  Future<List<ChatMessage>> getMessages(int threadId, {AppUser? user}) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getThreadMessages(threadId, user: user);
  }

  Future<ChatMessage> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
    AppUser? user,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.sendChatMessage(
      threadId,
      body: body,
      isCircular: isCircular,
      user: user,
    );
  }

  Future<List<ChatMessage>> postCircular({
    required String body,
    int? storeId,
    AppUser? user,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.postCircular(body: body, storeId: storeId, user: user);
  }

  Future<void> markThreadRead(int threadId, {AppUser? user}) async {
    await Future.delayed(const Duration(milliseconds: 20));
    _db.markThreadRead(threadId, user: user);
  }

  ChatMessage? simulateIncomingReply(
    int threadId, {
    required String promptText,
    AppUser? user,
  }) {
    return _db.simulateIncomingReply(
      threadId,
      promptText: promptText,
      user: user,
    );
  }
}
