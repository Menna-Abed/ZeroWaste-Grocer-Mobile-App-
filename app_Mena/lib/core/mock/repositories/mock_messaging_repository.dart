import '../../../features/auth/domain/models/app_user.dart';
import '../../../features/messaging/domain/models/chat_models.dart';
import '../../../features/messaging/domain/repositories/messaging_repository.dart';
import '../datasources/messaging_mock_datasource.dart';

class MockMessagingRepository implements MessagingRepository {
  MockMessagingRepository({this.currentUserReader});

  final MessagingMockDataSource _dataSource = MessagingMockDataSource();
  final AppUser? Function()? currentUserReader;

  @override
  Future<List<ChatThread>> getThreads({int? storeId}) {
    return _dataSource.getThreads(
      storeId: storeId,
      user: currentUserReader?.call(),
    );
  }

  @override
  Future<List<ChatMessage>> getMessages(int threadId) {
    return _dataSource.getMessages(
      threadId,
      user: currentUserReader?.call(),
    );
  }

  @override
  Future<ChatMessage> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
  }) {
    return _dataSource.sendMessage(
      threadId,
      body: body,
      isCircular: isCircular,
      user: currentUserReader?.call(),
    );
  }

  @override
  Future<List<ChatMessage>> postCircular({
    required String body,
    int? storeId,
  }) {
    return _dataSource.postCircular(
      body: body,
      storeId: storeId,
      user: currentUserReader?.call(),
    );
  }

  @override
  Future<void> markThreadRead(int threadId) {
    return _dataSource.markThreadRead(
      threadId,
      user: currentUserReader?.call(),
    );
  }

  ChatMessage? simulateIncomingReply(int threadId, {required String promptText}) {
    return _dataSource.simulateIncomingReply(
      threadId,
      promptText: promptText,
      user: currentUserReader?.call(),
    );
  }
}
