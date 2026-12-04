import 'package:dio/dio.dart';

import '../models/messaging_models.dart';

class MessagingRemoteDataSource {
  MessagingRemoteDataSource(this._dio);

  final Dio _dio;

  Future<List<ChatThreadModel>> getThreads({int? storeId}) async {
    final response = await _dio.get(
      '/messages/threads',
      queryParameters: storeId != null ? {'store_id': storeId} : null,
    );
    final rawList = response.data as List<dynamic>;
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(ChatThreadModel.fromJson)
        .toList(growable: false);
  }

  Future<List<ChatMessageModel>> getMessages(int threadId) async {
    final response = await _dio.get('/messages/$threadId');
    final rawList = response.data as List<dynamic>;
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(ChatMessageModel.fromJson)
        .toList(growable: false);
  }

  Future<ChatMessageModel> sendMessage(
    int threadId, {
    required String body,
    bool isCircular = false,
  }) async {
    final response = await _dio.post(
      '/messages/$threadId/send',
      data: {
        'body': body,
        'is_circular': isCircular,
      },
    );
    return ChatMessageModel.fromJson(response.data as Map<String, dynamic>);
  }

  Future<List<ChatMessageModel>> postCircular({
    required String body,
    int? storeId,
  }) async {
    final response = await _dio.post(
      '/messages/circular',
      data: {
        'body': body,
        'store_id': ?storeId,
      },
    );
    final rawList = response.data as List<dynamic>;
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(ChatMessageModel.fromJson)
        .toList(growable: false);
  }

  Future<void> markThreadRead(int threadId) async {
    await _dio.post('/messages/$threadId/read');
  }
}
