import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_admin_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/repositories/remote_admin_repository.dart';
import '../domain/models/admin_models.dart';
import '../domain/repositories/admin_repository.dart';

bool _canAccessAdmin(AppUser? user) =>
    user != null && user.token.isNotEmpty && user.role == UserRole.systemAdmin;

/// Repository provider switching between live FastAPI Admin endpoints and [MockDatabase].
final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockAdminRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteAdminRepository(dio: dio);
});

/// Admin branch control summaries (manager, staff count, SKU count, stock).
final adminBranchesProvider =
    FutureProvider<List<AdminBranchSummary>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) return const [];
  return ref.watch(adminRepositoryProvider).getBranches();
});

/// Aggregated enterprise-wide analytics KPIs.
final adminGlobalAnalyticsProvider =
    FutureProvider<AdminGlobalAnalytics>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) {
    return const AdminGlobalAnalytics(
      totalStores: 0,
      totalProducts: 0,
      totalActiveStock: 0,
      totalDivertedKg: 0,
    );
  }
  return ref.watch(adminRepositoryProvider).getGlobalAnalytics();
});

/// Staff members assigned to a specific branch [storeId].
final branchStaffProvider =
    FutureProvider.autoDispose.family<List<StaffMember>, int>((ref, storeId) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) return const [];
  return ref.watch(adminRepositoryProvider).getBranchStaff(storeId);
});

/// All staff & Enterprise Admin accounts (optionally filtered by [storeId]).
final allStaffUsersProvider =
    FutureProvider.autoDispose.family<List<StaffMember>, int?>((ref, storeId) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) return const [];
  return ref.watch(adminRepositoryProvider).getAllStaffUsers(storeId: storeId);
});

/// Global Master Catalog SKUs managed by Enterprise Admin.
final masterCatalogProvider =
    FutureProvider<List<MasterProductItem>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) return const [];
  return ref.watch(adminRepositoryProvider).getMasterCatalog();
});

/// Branch-specific product assortment & available master catalog additions.
final branchCatalogProvider = FutureProvider.autoDispose
    .family<BranchCatalogOverview, int>((ref, storeId) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAdmin(user)) {
    return BranchCatalogOverview(
      storeId: storeId,
      storeName: '',
      assignedItems: const [],
      availableMasterItems: const [],
    );
  }
  return ref.watch(adminRepositoryProvider).getBranchCatalog(storeId);
});
