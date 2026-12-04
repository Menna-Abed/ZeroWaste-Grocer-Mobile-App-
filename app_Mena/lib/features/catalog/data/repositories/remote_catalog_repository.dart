import 'package:dio/dio.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/offline/offline_queue_service.dart';
import '../../domain/models/product.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../datasources/catalog_remote_datasource.dart';

class RemoteCatalogRepository implements CatalogRepository {
  RemoteCatalogRepository({CatalogRemoteDataSource? remoteDataSource, Dio? dio})
      : _remoteDataSource = remoteDataSource ?? CatalogRemoteDataSource(dio ?? Dio());

  final CatalogRemoteDataSource _remoteDataSource;

  @override
  Future<List<Product>> getProducts(int storeId) {
    return guardApiCall(() => _remoteDataSource.getProducts(storeId));
  }

  @override
  Future<List<ProductBatch>> getBatches(int productId) {
    return guardApiCall(() => _remoteDataSource.getBatches(productId));
  }

  @override
  Future<void> submitAudit(int storeId, List<AuditEntry> entries) async {
    try {
      await _remoteDataSource.submitAudit(storeId, entries);
    } on BranchForbiddenException {
      rethrow;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        throw BranchForbiddenException.fromDioException(e);
      }
      if (isNonRetryableClientError(e)) {
        rethrow;
      }
      // Buffer offline only when network/server unavailability occurs
      await OfflineQueueService.enqueueAudit(storeId, entries);
    } catch (_) {
      await OfflineQueueService.enqueueAudit(storeId, entries);
    }
  }
}
