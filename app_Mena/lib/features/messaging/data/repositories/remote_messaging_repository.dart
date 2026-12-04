import 'package:dio/dio.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../domain/models/chat_models.dart';
import '../../domain/repositories/messaging_repository.dart';
import '../datasources/messaging_remote_datasource.dart';

class RemoteMessagingRepository implements MessagingRepository {
  RemoteMessagingRepository({required Dio dio})
      : _dataSource = MessagingRemoteDataSource(dio);

  final MessagingRemoteDataSource _dataSource;

  @override
  Future<List<ChatThread>> getThreads({int? storeId}) =>
      guardApiCall(() => _dataSource.getThreads(storeId: storeId));

  @override
  Future<List<ChatMessage>> getMessages(int threadId) =>
      guardApiCall(() => _dataSource.getMessages(threadId));

  @override
  Future<ChatMessage> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
  }) =>
      guardApiCall(
        () => _dataSource.sendMessage(threadId, body: body, isCircular: isCircular),
      );

  @override
  Future<List<ChatMessage>> postCircular({
    required String body,
    int? storeId,
  }) =>
      guardApiCall(
        () => _dataSource.postCircular(body: body, storeId: storeId),
      );

  @override
  Future<void> markThreadRead(int threadId) =>
      guardApiCall(() => _dataSource.markThreadRead(threadId));
}
