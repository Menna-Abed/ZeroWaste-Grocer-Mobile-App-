import '../../../features/admin/domain/models/admin_models.dart';
import '../../../features/catalog/domain/models/product.dart';
import '../mock_database.dart';

class AdminMockDataSource {
  final MockDatabase _db = MockDatabase.instance;

  Future<List<AdminBranchSummary>> getBranches() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getAdminBranches();
  }

  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
    List<CustomStaffInput> customStaff = const [],
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.createAdminBranch(
      name: name,
      location: location,
      seedDefaultCatalog: seedDefaultCatalog,
      customStaff: customStaff.map((c) => c.toJson()).toList(growable: false),
    );
  }

  Future<void> deleteBranch(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    _db.deleteAdminBranch(storeId);
  }

  Future<AdminGlobalAnalytics> getGlobalAnalytics() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getAdminGlobalAnalytics();
  }

  Future<List<StaffMember>> getBranchStaff(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getBranchStaff(storeId);
  }

  Future<List<StaffMember>> getAllStaffUsers({int? storeId}) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getAllStaffUsers(storeId: storeId);
  }

  Future<StaffMember> createStaffUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
    int? storeId,
    String? username,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.createStaffUser(
      fullName: fullName,
      email: email,
      password: password,
      role: role,
      storeId: storeId,
      username: username,
    );
  }

  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
    String? fullName,
    String? email,
    String? username,
    String? password,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.updateUserAssignment(
      userId,
      role: role,
      storeId: storeId,
      fullName: fullName,
      email: email,
      username: username,
      password: password,
    );
  }

  Future<void> deleteStaffUser(String userId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    _db.deleteStaffUser(userId);
  }

  Future<List<MasterProductItem>> getMasterCatalog() async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getMasterCatalog();
  }

  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.createMasterProduct(
      sku: sku,
      name: name,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
    );
  }

  Future<MasterProductItem> updateMasterProduct(
    int masterProductId, {
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.updateMasterProduct(
      masterProductId,
      sku: sku,
      name: name,
      category: category,
      unitCost: unitCost,
      unitPrice: unitPrice,
      shelfLifeDays: shelfLifeDays,
      safetyStock: safetyStock,
    );
  }

  Future<void> deleteMasterProduct(int masterProductId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    _db.deleteMasterProduct(masterProductId);
  }

  Future<BranchCatalogOverview> getBranchCatalog(int storeId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.getBranchCatalog(storeId);
  }

  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) async {
    await Future.delayed(const Duration(milliseconds: 40));
    return _db.addMasterProductToBranch(storeId, masterProductId);
  }

  Future<void> removeProductFromBranch(int storeId, int productId) async {
    await Future.delayed(const Duration(milliseconds: 40));
    _db.removeProductFromBranch(storeId, productId);
  }
}
