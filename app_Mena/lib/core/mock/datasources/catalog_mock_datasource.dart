import '../mock_database.dart';
import 'package:zerowaste_grocer/features/auth/domain/models/app_user.dart';
import 'package:zerowaste_grocer/features/catalog/domain/models/product.dart';

class CatalogMockDataSource {
  CatalogMockDataSource({AppUser? Function()? currentUserReader})
      : _currentUserReader = currentUserReader;

  final MockDatabase _db = MockDatabase.instance;
  final AppUser? Function()? _currentUserReader;

  AppUser? get _actor => _currentUserReader?.call() ?? _db.currentUser;

  Future<List<Product>> getProducts(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getProducts(storeId, user: _actor);
  }

  Future<List<ProductBatch>> getBatches(int productId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return _db.getBatches(productId, user: _actor);
  }

  Future<void> submitAudit(int storeId, List<AuditEntry> entries) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _db.submitAudit(storeId, entries, user: _actor);
  }
}
