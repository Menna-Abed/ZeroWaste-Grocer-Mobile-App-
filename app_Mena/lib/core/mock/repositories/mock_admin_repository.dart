import '../../../features/admin/domain/models/admin_models.dart';
import '../../../features/admin/domain/repositories/admin_repository.dart';
import '../../../features/catalog/domain/models/product.dart';
import '../datasources/admin_mock_datasource.dart';

class MockAdminRepository implements AdminRepository {
  final AdminMockDataSource _dataSource = AdminMockDataSource();

  @override
  Future<List<AdminBranchSummary>> getBranches() => _dataSource.getBranches();

  @override
  Future<AdminBranchSummary> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
    List<CustomStaffInput> customStaff = const [],
  }) =>
      _dataSource.createBranch(
        name: name,
        location: location,
        seedDefaultCatalog: seedDefaultCatalog,
        customStaff: customStaff,
      );

  @override
  Future<void> deleteBranch(int storeId) => _dataSource.deleteBranch(storeId);

  @override
  Future<AdminGlobalAnalytics> getGlobalAnalytics() =>
      _dataSource.getGlobalAnalytics();

  @override
  Future<List<StaffMember>> getBranchStaff(int storeId) =>
      _dataSource.getBranchStaff(storeId);

  @override
  Future<List<StaffMember>> getAllStaffUsers({int? storeId}) =>
      _dataSource.getAllStaffUsers(storeId: storeId);

  @override
  Future<StaffMember> createStaffUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
    int? storeId,
    String? username,
  }) =>
      _dataSource.createStaffUser(
        fullName: fullName,
        email: email,
        password: password,
        role: role,
        storeId: storeId,
        username: username,
      );

  @override
  Future<StaffMember> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
    String? fullName,
    String? email,
    String? username,
    String? password,
  }) =>
      _dataSource.updateUserAssignment(
        userId,
        role: role,
        storeId: storeId,
        fullName: fullName,
        email: email,
        username: username,
        password: password,
      );

  @override
  Future<void> deleteStaffUser(String userId) =>
      _dataSource.deleteStaffUser(userId);

  @override
  Future<List<MasterProductItem>> getMasterCatalog() =>
      _dataSource.getMasterCatalog();

  @override
  Future<MasterProductItem> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) =>
      _dataSource.createMasterProduct(
        sku: sku,
        name: name,
        category: category,
        unitCost: unitCost,
        unitPrice: unitPrice,
        shelfLifeDays: shelfLifeDays,
        safetyStock: safetyStock,
      );

  @override
  Future<MasterProductItem> updateMasterProduct(
    int masterProductId, {
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) =>
      _dataSource.updateMasterProduct(
        masterProductId,
        sku: sku,
        name: name,
        category: category,
        unitCost: unitCost,
        unitPrice: unitPrice,
        shelfLifeDays: shelfLifeDays,
        safetyStock: safetyStock,
      );

  @override
  Future<void> deleteMasterProduct(int masterProductId) =>
      _dataSource.deleteMasterProduct(masterProductId);

  @override
  Future<BranchCatalogOverview> getBranchCatalog(int storeId) =>
      _dataSource.getBranchCatalog(storeId);

  @override
  Future<BranchCatalogItem> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) =>
      _dataSource.addMasterProductToBranch(storeId, masterProductId);

  @override
  Future<void> removeProductFromBranch(int storeId, int productId) =>
      _dataSource.removeProductFromBranch(storeId, productId);
}
