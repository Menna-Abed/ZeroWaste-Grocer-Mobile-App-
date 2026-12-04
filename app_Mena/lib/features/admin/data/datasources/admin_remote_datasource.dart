import 'package:dio/dio.dart';

import '../../../catalog/domain/models/product.dart';
import '../../domain/models/admin_models.dart';
import '../models/admin_api_models.dart';

class AdminRemoteDataSource {
  AdminRemoteDataSource(this._dio);

  final Dio _dio;

  Future<List<AdminBranchSummaryModel>> getBranches() async {
    final res = await _dio.get('/admin/branches');
    return (res.data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(AdminBranchSummaryModel.fromJson)
        .toList(growable: false);
  }

  Future<AdminBranchSummaryModel> createBranch({
    required String name,
    required String location,
    bool seedDefaultCatalog = true,
    List<CustomStaffInput> customStaff = const [],
  }) async {
    final res = await _dio.post(
      '/admin/branches',
      data: {
        'name': name,
        'location': location,
        'seed_default_catalog': seedDefaultCatalog,
        if (customStaff.isNotEmpty)
          'custom_staff': customStaff.map((c) => c.toJson()).toList(growable: false),
      },
    );
    return AdminBranchSummaryModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteBranch(int storeId) async {
    await _dio.delete('/admin/branches/$storeId');
  }

  Future<AdminGlobalAnalyticsModel> getGlobalAnalytics() async {
    final res = await _dio.get('/admin/analytics/global');
    return AdminGlobalAnalyticsModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<List<StaffMemberModel>> getBranchStaff(int storeId) async {
    final res = await _dio.get('/admin/branches/$storeId/staff');
    return (res.data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(StaffMemberModel.fromJson)
        .toList(growable: false);
  }

  Future<List<StaffMemberModel>> getAllStaffUsers({int? storeId}) async {
    final res = await _dio.get(
      '/admin/users',
      queryParameters: storeId != null ? {'store_id': storeId} : null,
    );
    return (res.data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(StaffMemberModel.fromJson)
        .toList(growable: false);
  }

  Future<StaffMemberModel> createStaffUser({
    required String fullName,
    required String email,
    required String password,
    required String role,
    int? storeId,
    String? username,
  }) async {
    final res = await _dio.post(
      '/admin/users',
      data: {
        'full_name': fullName,
        'email': email,
        'password': password,
        'role': role,
        'store_id': ?storeId,
        if (username != null && username.trim().isNotEmpty)
          'username': username.trim(),
      },
    );
    return StaffMemberModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<StaffMemberModel> updateUserAssignment(
    String userId, {
    String? role,
    int? storeId,
    String? fullName,
    String? email,
    String? username,
    String? password,
  }) async {
    final res = await _dio.patch(
      '/admin/users/$userId',
      data: {
        'role': ?role,
        'store_id': ?storeId,
        'full_name': ?fullName,
        'email': ?email,
        'username': ?username,
        if (password != null && password.trim().isNotEmpty)
          'password': password.trim(),
      },
    );
    return StaffMemberModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteStaffUser(String userId) async {
    await _dio.delete('/admin/users/$userId');
  }

  Future<List<MasterProductModel>> getMasterCatalog() async {
    final res = await _dio.get('/admin/master-catalog');
    return (res.data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(MasterProductModel.fromJson)
        .toList(growable: false);
  }

  Future<MasterProductModel> createMasterProduct({
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) async {
    final res = await _dio.post(
      '/admin/master-catalog',
      data: {
        'sku': sku,
        'name': name,
        'category': category.name,
        'unit_cost': unitCost,
        'unit_price': unitPrice,
        'shelf_life_days': shelfLifeDays,
        'safety_stock': safetyStock,
      },
    );
    return MasterProductModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<MasterProductModel> updateMasterProduct(
    int masterProductId, {
    required String sku,
    required String name,
    required ProductCategory category,
    required double unitCost,
    required double unitPrice,
    required int shelfLifeDays,
    required int safetyStock,
  }) async {
    final res = await _dio.put(
      '/admin/master-catalog/$masterProductId',
      data: {
        'sku': sku,
        'name': name,
        'category': category.name,
        'unit_cost': unitCost,
        'unit_price': unitPrice,
        'shelf_life_days': shelfLifeDays,
        'safety_stock': safetyStock,
      },
    );
    return MasterProductModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteMasterProduct(int masterProductId) async {
    await _dio.delete('/admin/master-catalog/$masterProductId');
  }

  Future<BranchCatalogOverviewModel> getBranchCatalog(int storeId) async {
    final res = await _dio.get('/admin/branches/$storeId/catalog');
    return BranchCatalogOverviewModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<BranchCatalogItemModel> addMasterProductToBranch(
    int storeId,
    int masterProductId,
  ) async {
    final res = await _dio.post(
      '/admin/branches/$storeId/catalog',
      data: {'master_product_id': masterProductId},
    );
    return BranchCatalogItemModel.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> removeProductFromBranch(int storeId, int productId) async {
    await _dio.delete('/admin/branches/$storeId/catalog/$productId');
  }
}
