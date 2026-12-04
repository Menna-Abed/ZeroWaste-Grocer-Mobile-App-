import 'package:dio/dio.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/offline/offline_queue_service.dart';
import '../../domain/models/recommendation.dart';
import '../../domain/repositories/reorder_repository.dart';
import '../datasources/reorder_remote_datasource.dart';

class RemoteReorderRepository implements ReorderRepository {
  RemoteReorderRepository({ReorderRemoteDataSource? remoteDataSource, Dio? dio})
      : _remoteDataSource = remoteDataSource ?? ReorderRemoteDataSource(dio ?? Dio());

  final ReorderRemoteDataSource _remoteDataSource;

  @override
  Future<List<Recommendation>> getRecommendations(
    int storeId, [
    DateTime? targetDate,
    bool activeOnly = false,
  ]) {
    return guardApiCall(
      () => _remoteDataSource.getRecommendations(storeId, targetDate, activeOnly),
    );
  }

  @override
  Future<bool> approve(ApprovalRequest request) async {
    try {
      return await _remoteDataSource.approve(request);
    } on BranchForbiddenException {
      rethrow;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        throw BranchForbiddenException.fromDioException(e);
      }
      if (isNonRetryableClientError(e)) {
        rethrow;
      }
      // Optimistic offline approval buffered in Hive
      await OfflineQueueService.enqueueApproval(request);
      return true;
    } catch (_) {
      await OfflineQueueService.enqueueApproval(request);
      return true;
    }
  }

  @override
  Future<void> dismiss(int storeId, int productId, [DateTime? targetDate]) {
    return guardApiCall(() => _remoteDataSource.dismiss(storeId, productId, targetDate));
  }

  @override
  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request) {
    return guardApiCall(() => _remoteDataSource.submitCustomOrder(request));
  }

  @override
  Future<List<ApprovedOrder>> getApprovedOrders(int storeId) {
    return guardApiCall(() => _remoteDataSource.getApprovedOrders(storeId));
  }
}
