import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import '../../domain/models/recommendation.dart';
import '../models/reorder_models.dart';

class ReorderRemoteDataSource {
  const ReorderRemoteDataSource(this._dio);

  final Dio _dio;

  Future<List<Recommendation>> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    bool activeOnly = false,
  ]) async {
    final queryParams = <String, dynamic>{
      'store_id': storeId,
    };
    if (targetDate != null) {
      queryParams['target_date'] = DateFormat('yyyy-MM-dd').format(targetDate);
    }
    if (activeOnly) {
      queryParams['active_only'] = true;
    }
    final response = await _dio.get(
      '/replenishment/recommendations',
      queryParameters: queryParams,
    );

    final data = response.data as Map<String, dynamic>;
    final items = data['items'] as List<dynamic>? ?? [];
    return items
        .map((item) => RecommendationModel.fromJson(item as Map<String, dynamic>).toDomain())
        .toList();
  }

  Future<bool> approve(ApprovalRequest request) async {
    final response = await _dio.post(
      '/replenishment/approve',
      data: ApprovalRequestModel.toJson(request),
    );
    return response.statusCode == 200 || response.statusCode == 201;
  }

  Future<void> dismiss(int storeId, int productId, [DateTime? targetDate]) async {
    final payload = <String, dynamic>{
      'store_id': storeId,
      'product_id': productId,
      if (targetDate != null) 'target_date': DateFormat('yyyy-MM-dd').format(targetDate),
    };
    await _dio.post('/replenishment/dismiss', data: payload);
  }

  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request) async {
    final response = await _dio.post(
      '/replenishment/custom-order',
      data: CustomOrderRequestModel.toJson(request),
    );
    final data = response.data as Map<String, dynamic>;
    return ApprovedOrderModel.fromJson(data).toDomain();
  }

  Future<List<ApprovedOrder>> getApprovedOrders(int storeId) async {
    final response = await _dio.get(
      '/replenishment/orders',
      queryParameters: {'store_id': storeId},
    );
    final data = response.data as Map<String, dynamic>;
    final items = data['items'] as List<dynamic>? ?? [];
    return items
        .map((item) => ApprovedOrderModel.fromJson(item as Map<String, dynamic>).toDomain())
        .toList();
  }
}
