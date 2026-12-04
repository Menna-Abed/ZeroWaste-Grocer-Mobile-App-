import '../../domain/models/app_user.dart';

class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.role,
    required this.token,
    this.email,
    this.username,
    this.avatarUrl,
    this.storeId,
    this.assignedStores = const [],
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    // Handles both {"token": ..., "user": {...}} and flat user JSON
    final userJson = json.containsKey('user') && json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : json;

    final token = json['token'] as String? ?? userJson['token'] as String? ?? '';
    final id = userJson['id']?.toString() ?? '';
    final name = userJson['name'] as String? ?? '';
    final email = userJson['email'] as String?;
    final username = userJson['username'] as String?;
    final avatarUrl = userJson['avatar_url'] as String?;
    final roleStr = userJson['role'] as String? ?? userJson['role_id'] as String? ?? 'storeManager';
    final rawStoreId = (userJson['store_id'] as num?)?.toInt() ??
        (userJson['branch_id'] as num?)?.toInt() ??
        (json['store_id'] as num?)?.toInt() ??
        (json['branch_id'] as num?)?.toInt();

    final rawAssigned = userJson['assigned_stores'] ??
        userJson['assignedStores'] ??
        json['assigned_stores'] ??
        json['assignedStores'];
    final List<int> assignedStores;
    if (rawAssigned is List) {
      assignedStores = rawAssigned
          .map((e) => (e as num?)?.toInt())
          .whereType<int>()
          .toList(growable: false);
    } else if (rawStoreId != null) {
      assignedStores = [rawStoreId];
    } else {
      assignedStores = const [];
    }

    final storeId = rawStoreId ?? (assignedStores.isNotEmpty ? assignedStores.first : null);

    UserRole role;
    switch (roleStr.toLowerCase()) {
      case 'inventoryclerk':
      case 'clerk':
        role = UserRole.inventoryClerk;
        break;
      case 'inventoryauditor':
      case 'auditor':
        role = UserRole.inventoryAuditor;
        break;
      case 'systemadmin':
      case 'enterpriseadmin':
      case 'admin':
        role = UserRole.systemAdmin;
        break;
      case 'storemanager':
      case 'manager':
      default:
        role = UserRole.storeManager;
        break;
    }

    return UserModel(
      id: id,
      name: name,
      role: role,
      token: token,
      email: email,
      username: username,
      avatarUrl: avatarUrl,
      storeId: storeId,
      assignedStores: assignedStores,
    );
  }

  final String id;
  final String name;
  final UserRole role;
  final String token;
  final String? email;
  final String? username;
  final String? avatarUrl;
  final int? storeId;
  final List<int> assignedStores;

  AppUser toDomain() {
    return AppUser(
      id: id,
      name: name,
      role: role,
      token: token,
      email: email,
      username: username,
      avatarUrl: avatarUrl,
      storeId: storeId,
      assignedStores: assignedStores,
    );
  }
}

class StoreModel {
  const StoreModel({
    required this.id,
    required this.name,
    required this.location,
  });

  factory StoreModel.fromJson(Map<String, dynamic> json) {
    return StoreModel(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String? ?? '',
      location: json['location'] as String? ?? '',
    );
  }

  final int id;
  final String name;
  final String location;

  Store toDomain() {
    return Store(
      id: id,
      name: name,
      location: location,
    );
  }
}
