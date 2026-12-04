import '../../../catalog/domain/models/product.dart';
import '../models/admin_models.dart';

abstract class AdminRepository {
  Future<List<AdminBranchSummary>> getBranches();

  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
    List<CustomStaffInput> customStaff = const [],
  });

  Future<void> deleteBranch(int storeId);

  Future<AdminGlobalAnalytics> getGlobalAnalytics();

  Future<List<StaffMember>> getBranchStaff(int storeId);

  Future<List<StaffMember>> getAllStaffUsers({int? storeId});

  Future<StaffMember> createStaffUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
    int? storeId,
    String? username,
  });

  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
    String? fullName,
    String? email,
    String? username,
    String? password,
  });

  Future<void> deleteStaffUser(String userId);

  Future<List<MasterProductItem>> getMasterCatalog();

  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  });

  Future<MasterProductItem> updateMasterProduct(
    int masterProductId, {
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  });

  Future<void> deleteMasterProduct(int masterProductId);

  Future<BranchCatalogOverview> getBranchCatalog(int storeId);

  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  );

  Future<void> removeProductFromBranch(int storeId, int productId);
}
