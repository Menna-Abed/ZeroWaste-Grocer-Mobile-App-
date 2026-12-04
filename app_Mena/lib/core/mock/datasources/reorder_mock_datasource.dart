import '../mock_database.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';

class ReorderMockDataSource {
  ReorderMockDataSource({AppUser? Function()? currentUserReader})
      : _currentUserReader = currentUserReader;

  final MockDatabase _db = MockDatabase.instance;
  final AppUser? Function()? _currentUserReader;

  AppUser? get _actor => _currentUserReader?.call() ?? _db.currentUser;

  Future<List<Recommendation>> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    bool activeOnly = false,
  ]) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getRecommendations(storeId, targetDate, _actor, activeOnly);
  }

  Future<bool> approve(ApprovalRequest request) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.approveRecommendations(request, user: _actor);
  }

  Future<void> dismiss(int storeId, int productId, [DateTime? targetDate]) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _db.dismissRecommendation(storeId, productId, user: _actor);
  }

  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.submitCustomOrder(request, user: _actor);
  }

  Future<List<ApprovedOrder>> getApprovedOrders(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getApprovedOrders(storeId, user: _actor);
  }
}
