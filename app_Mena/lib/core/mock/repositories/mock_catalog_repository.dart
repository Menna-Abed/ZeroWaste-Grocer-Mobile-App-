import 'package:dio/dio.dart';
import 'package:zerowaste_grocer/core/network/api_exceptions.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';
import 'package:zerowaste_grocer/features/catalog/domain/repositories/catalog_repository.dart';
import '../datasources/catalog_mock_datasource.dart';

class MockCatalogRepository implements CatalogRepository {
  MockCatalogRepository({
    CatalogMockDataSource? dataSource,
    AppUser? Function()? currentUserReader,
  }) : _dataSource = dataSource ?? CatalogMockDataSource(currentUserReader: currentUserReader);

  final CatalogMockDataSource _dataSource;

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
  Future<List<Product>> getProducts(int storeId) =>
      _runGuarded(() => _dataSource.getProducts(storeId));

  @override
  Future<List<ProductBatch>> getBatches(int productId) =>
      _runGuarded(() => _dataSource.getBatches(productId));

  @override
  Future<void> submitAudit(int storeId, List<AuditEntry> entries) =>
      _runGuarded(() => _dataSource.submitAudit(storeId, entries));
}
