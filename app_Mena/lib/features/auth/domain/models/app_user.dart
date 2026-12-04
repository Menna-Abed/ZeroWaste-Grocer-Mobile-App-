/// Roles available within the ZeroWaste Grocer platform.
enum UserRole {
  storeManager,
  inventoryAuditor,
  systemAdmin,
  inventoryClerk,
}

/// Represents an authenticated user of the application.
class AppUser {
  const AppUser({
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

  final String id;
  final String name;
  final UserRole role;
  final String token;
  final String? email;
  final String? username;
  final String? avatarUrl;
  final int? storeId;
  final List<int> assignedStores;

  /// Effective list of authorized store IDs for this user.
  /// Falls back to `[storeId!]` if [assignedStores] was not explicitly populated.
  List<int> get effectiveAssignedStores {
    if (assignedStores.isNotEmpty) return assignedStores;
    if (storeId != null) return [storeId!];
    return const [];
  }

  /// Returns true if this user is authorized to access [targetStoreId].
  bool canAccessStore(int targetStoreId) {
    if (role == UserRole.systemAdmin) return true;
    return effectiveAssignedStores.contains(targetStoreId);
  }

  AppUser copyWith({
    String? id,
    String? name,
    UserRole? role,
    String? token,
    String? email,
    String? username,
    String? avatarUrl,
    int? storeId,
    List<int>? assignedStores,
  }) {
    return AppUser(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      token: token ?? this.token,
      email: email ?? this.email,
      username: username ?? this.username,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      storeId: storeId ?? this.storeId,
      assignedStores: assignedStores ?? this.assignedStores,
    );
  }
}

/// Represents a grocery retail location managed by the platform.
class Store {
  const Store({
    required this.id,
    required this.name,
    required this.location,
  });

  final int id;
  final String name;
  final String location;
}
