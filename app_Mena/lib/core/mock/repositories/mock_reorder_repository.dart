import 'package:dio/dio.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/reorder/domain/models/recommendation.dart';
import 'package:zerowaste_grocer/features/reorder/domain/repositories/reorder_repository.dart';
import '../datasources/reorder_mock_datasource.dart';

class MockReorderRepository implements ReorderRepository {
  MockReorderRepository({
    ReorderMockDataSource? dataSource,
    AppUser? Function()? currentUserReader,
  }) : _dataSource = dataSource ?? ReorderMockDataSource(currentUserReader: currentUserReader);

  final ReorderMockDataSource _dataSource;

  Future<T> _runGuarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on BranchForbiddenException catch (e) {
      notifyForbiddenAccess(e.message);
      rethrow;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        final forbidden = BranchForbiddenException.fromDioException(e);
        notifyForbiddenAccess(forbidden.message);
        throw forbidden;
      }
      rethrow;
    }
  }

  @override
  Future<List<Recommendation>> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    bool activeOnly = false,
  ]) =>
      _runGuarded(() => _dataSource.getRecommendations(storeId, targetDate, activeOnly));

  @override
  Future<bool> approve(ApprovalRequest request) =>
      _runGuarded(() => _dataSource.approve(request));

  @override
  Future<void> dismiss(int storeId, int productId, [DateTime? targetDate]) =>
      _runGuarded(() => _dataSource.dismiss(storeId, productId, targetDate));

  @override
  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request) =>
      _runGuarded(() => _dataSource.submitCustomOrder(request));

  @override
  Future<List<ApprovedOrder>> getApprovedOrders(int storeId) =>
      _runGuarded(() => _dataSource.getApprovedOrders(storeId));
}
