import '../../../catalog/domain/models/product.dart';
import '../../domain/models/admin_models.dart';

ProductCategory parseAdminCategory(String? raw) {
  switch ((raw ?? 'produce').trim().toLowerCase()) {
    case 'dairy':
      return ProductCategory.dairy;
    case 'bakery':
      return ProductCategory.bakery;
    case 'butchery':
    case 'meat':
      return ProductCategory.butchery;
    case 'produce':
    default:
      return ProductCategory.produce;
  }
}

class GeneratedCredentialModel extends GeneratedStaffCredential {
  const GeneratedCredentialModel({
    required super.role,
    required super.username,
    required super.email,
    required super.defaultPassword,
    required super.fullName,
  });

  factory GeneratedCredentialModel.fromJson(Map<String, dynamic> json) {
    return GeneratedCredentialModel(
      role: json['role'] as String? ?? 'clerk',
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      defaultPassword: json['default_password'] as String? ?? 'password123',
      fullName: json['full_name'] as String? ?? '',
    );
  }
}

class AdminBranchSummaryModel extends AdminBranchSummary {
  const AdminBranchSummaryModel({
    required super.id,
    required super.name,
    required super.location,
    super.manager,
    super.staffCount,
    super.productCount,
    super.activeStock,
    super.generatedAccounts,
  });

  factory AdminBranchSummaryModel.fromJson(Map<String, dynamic> json) {
    final mgrMap = json['manager'] as Map<String, dynamic>?;
    final rawCreds =
        (json['generated_accounts'] as List<dynamic>?) ?? const [];

    return AdminBranchSummaryModel(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      location: json['location'] as String? ?? '',
      manager: mgrMap == null
          ? null
          : AdminBranchManager(
              id: mgrMap['id']?.toString(),
              username: mgrMap['username'] as String?,
              fullName: mgrMap['full_name'] as String?,
              email: mgrMap['email'] as String?,
            ),
      staffCount: (json['staff_count'] as num?)?.toInt() ?? 0,
      productCount: (json['product_count'] as num?)?.toInt() ?? 0,
      activeStock: (json['active_stock'] as num?)?.toInt() ?? 0,
      generatedAccounts: rawCreds
          .whereType<Map<String, dynamic>>()
          .map(GeneratedCredentialModel.fromJson)
          .toList(growable: false),
    );
  }
}

class AdminGlobalAnalyticsModel extends AdminGlobalAnalytics {
  const AdminGlobalAnalyticsModel({
    required super.totalStores,
    required super.totalProducts,
    required super.totalActiveStock,
    required super.totalDivertedKg,
  });

  factory AdminGlobalAnalyticsModel.fromJson(Map<String, dynamic> json) {
    return AdminGlobalAnalyticsModel(
      totalStores: (json['total_stores'] as num?)?.toInt() ?? 0,
      totalProducts: (json['total_products'] as num?)?.toInt() ?? 0,
      totalActiveStock: (json['total_active_stock'] as num?)?.toInt() ?? 0,
      totalDivertedKg: (json['total_diverted_kg'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class StaffMemberModel extends StaffMember {
  const StaffMemberModel({
    required super.id,
    required super.username,
    required super.email,
    required super.fullName,
    required super.role,
    super.storeId,
    super.storeName,
    super.isActive,
    super.currentPassword,
  });

  factory StaffMemberModel.fromJson(Map<String, dynamic> json) {
    return StaffMemberModel(
      id: (json['id'] ?? '').toString(),
      username: json['username'] as String? ?? '',
      email: json['email'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      role: json['role'] as String? ?? 'clerk',
      storeId: (json['store_id'] as num?)?.toInt(),
      storeName: json['store_name'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      currentPassword: json['current_password'] as String?,
    );
  }
}

class MasterProductModel extends MasterProductItem {
  const MasterProductModel({
    required super.id,
    required super.sku,
    required super.name,
    required super.category,
    required super.unitCost,
    required super.unitPrice,
    required super.shelfLifeDays,
    required super.safetyStock,
    super.isPerishable,
  });

  factory MasterProductModel.fromJson(Map<String, dynamic> json) {
    return MasterProductModel(
      id: (json['id'] as num).toInt(),
      sku: json['sku'] as String? ?? '',
      name: json['name'] as String? ?? '',
      category: parseAdminCategory(json['category'] as String?),
      unitCost: (json['unit_cost'] as num?)?.toDouble() ?? 0.0,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      shelfLifeDays: (json['shelf_life_days'] as num?)?.toInt() ?? 5,
      safetyStock: (json['safety_stock'] as num?)?.toInt() ?? 5,
      isPerishable: json['is_perishable'] as bool? ?? true,
    );
  }
}

class BranchCatalogItemModel extends BranchCatalogItem {
  const BranchCatalogItemModel({
    required super.productId,
    required super.sku,
    required super.name,
    required super.category,
    required super.unitCost,
    required super.unitPrice,
    required super.shelfLifeDays,
    required super.safetyStock,
    required super.currentStock,
    super.isActive,
  });

  factory BranchCatalogItemModel.fromJson(Map<String, dynamic> json) {
    return BranchCatalogItemModel(
      productId: (json['product_id'] as num).toInt(),
      sku: json['sku'] as String? ?? '',
      name: json['name'] as String? ?? '',
      category: parseAdminCategory(json['category'] as String?),
      unitCost: (json['unit_cost'] as num?)?.toDouble() ?? 0.0,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      shelfLifeDays: (json['shelf_life_days'] as num?)?.toInt() ?? 5,
      safetyStock: (json['safety_stock'] as num?)?.toInt() ?? 5,
      currentStock: (json['current_stock'] as num?)?.toInt() ?? 0,
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

class BranchCatalogOverviewModel extends BranchCatalogOverview {
  const BranchCatalogOverviewModel({
    required super.storeId,
    required super.storeName,
    required super.assignedItems,
    required super.availableMasterItems,
  });

  factory BranchCatalogOverviewModel.fromJson(Map<String, dynamic> json) {
    final assigned = (json['assigned_items'] as List<dynamic>?) ?? const [];
    final available =
        (json['available_master_items'] as List<dynamic>?) ?? const [];
    return BranchCatalogOverviewModel(
      storeId: (json['store_id'] as num).toInt(),
      storeName: json['store_name'] as String? ?? '',
      assignedItems: assigned
          .whereType<Map<String, dynamic>>()
          .map(BranchCatalogItemModel.fromJson)
          .toList(growable: false),
      availableMasterItems: available
          .whereType<Map<String, dynamic>>()
          .map(MasterProductModel.fromJson)
          .toList(growable: false),
    );
  }
}
