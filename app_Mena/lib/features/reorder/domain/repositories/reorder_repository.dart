import '../models/recommendation.dart';

abstract class ReorderRepository {
  Future<List<Recommendation>> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    bool activeOnly = false,
  ]);
  Future<bool> approve(ApprovalRequest request);
  Future<void> dismiss(int storeId, int productId, [DateTime? targetDate]);
  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request);
  Future<List<ApprovedOrder>> getApprovedOrders(int storeId);
}
