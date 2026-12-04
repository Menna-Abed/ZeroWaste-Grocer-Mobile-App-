import '../../../catalog/domain/models/product.dart';

class AdminBranchManager {
  const AdminBranchManager({
    this.id,
    this.username,
    this.fullName,
    this.email,
  });

  final String? id;
  final String? username;
  final String? fullName;
  final String? email;
}

class GeneratedStaffCredential {
  const GeneratedStaffCredential({
    required this.role,
    required this.username,
    required this.email,
    required this.defaultPassword,
    required this.fullName,
  });

  final String role;
  final String username;
  final String email;
  final String defaultPassword;
  final String fullName;

  String get roleLabel =>
      role.isEmpty ? '' : '${role[0].toUpperCase()}${role.substring(1)}';
}

class AdminBranchSummary {
  const AdminBranchSummary({
    required this.id,
    required this.name,
    required this.location,
    this.manager,
    this.staffCount = 0,
    this.productCount = 0,
    this.activeStock = 0,
    this.generatedAccounts = const [],
  });

  final int id;
  final String name;
  final String location;
  final AdminBranchManager? manager;
  final int staffCount;
  final int productCount;
  final int activeStock;
  final List<GeneratedStaffCredential> generatedAccounts;
}

class AdminGlobalAnalytics {
  const AdminGlobalAnalytics({
    required this.totalStores,
    required this.totalProducts,
    required this.totalActiveStock,
    required this.totalDivertedKg,
  });

  final int totalStores;
  final int totalProducts;
  final int totalActiveStock;
  final double totalDivertedKg;
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.username,
    required this.email,
    required this.fullName,
    required this.role,
    this.storeId,
    this.storeName,
    this.isActive = true,
    this.currentPassword,
  });

  final String id;
  final String username;
  final String email;
  final String fullName;
  final String role;
  final int? storeId;
  final String? storeName;
  final bool isActive;
  final String? currentPassword;

  String get roleLabel {
    switch (role.toLowerCase()) {
      case 'manager':
        return 'Store Manager';
      case 'auditor':
        return 'Inventory Auditor';
      case 'clerk':
        return 'Inventory Clerk';
      case 'admin':
        return 'Enterprise Admin';
      default:
        return role;
    }
  }
}

class MasterProductItem {
  const MasterProductItem({
    required this.id,
    required this.sku,
    required this.name,
    required this.category,
    required this.unitCost,
    required this.unitPrice,
    required this.shelfLifeDays,
    required this.safetyStock,
    this.isPerishable = true,
  });

  final int id;
  final String sku;
  final String name;
  final ProductCategory category;
  final double unitCost;
  final double unitPrice;
  final int shelfLifeDays;
  final int safetyStock;
  final bool isPerishable;
}

class BranchCatalogItem {
  const BranchCatalogItem({
    required this.productId,
    required this.sku,
    required this.name,
    required this.category,
    required this.unitCost,
    required this.unitPrice,
    required this.shelfLifeDays,
    required this.safetyStock,
    required this.currentStock,
    this.isActive = true,
  });

  final int productId;
  final String sku;
  final String name;
  final ProductCategory category;
  final double unitCost;
  final double unitPrice;
  final int shelfLifeDays;
  final int safetyStock;
  final int currentStock;
  final bool isActive;
}

class BranchCatalogOverview {
  const BranchCatalogOverview({
    required this.storeId,
    required this.storeName,
    required this.assignedItems,
    required this.availableMasterItems,
  });

  final int storeId;
  final String storeName;
  final List<BranchCatalogItem> assignedItems;
  final List<MasterProductItem> availableMasterItems;
}

class CustomStaffInput {
  const CustomStaffInput({
    required this.fullName,
    required this.email,
    required this.password,
    this.role = 'clerk',
  });

  final String fullName;
  final String email;
  final String password;
  final String role;

  Map<String, String> toJson() => {
        'full_name': fullName,
        'email': email,
        'password': password,
        'role': role,
      };
}
