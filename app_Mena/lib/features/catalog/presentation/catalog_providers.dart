import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_catalog_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/repositories/remote_catalog_repository.dart';
import '../domain/models/product.dart';
import '../domain/repositories/catalog_repository.dart';

/// Repository provider for Catalog
final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockCatalogRepository(
      currentUserReader: () => ref.read(currentUserProvider),
    );
  }
  final dio = ref.watch(dioProvider);
  return RemoteCatalogRepository(dio: dio);
});

/// Read call provider for products in the active store
final productsProvider = FutureProvider<List<Product>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.token.isEmpty) return [];
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(catalogRepositoryProvider);
  return repository.getProducts(storeId);
});

/// Read call provider for batches associated with a specific product SKU
final productBatchesProvider = FutureProvider.family<List<ProductBatch>, int>((ref, productId) async {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.token.isEmpty) return [];
  final repository = ref.watch(catalogRepositoryProvider);
  return repository.getBatches(productId);
});
