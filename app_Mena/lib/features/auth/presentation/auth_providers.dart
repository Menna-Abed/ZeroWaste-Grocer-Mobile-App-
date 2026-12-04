import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_auth_repository.dart';
import '../../../core/network/dio_client.dart';
import '../data/repositories/remote_auth_repository.dart';
import '../domain/models/app_user.dart';
import '../domain/repositories/auth_repository.dart';

/// Currently authenticated user, or null if unauthenticated / logged out
final currentUserProvider = StateProvider<AppUser?>((ref) => null);

/// Currently selected active store ID.
/// Automatically defaults to the authenticated user's primary assigned branch.
final activeStoreIdProvider = StateProvider<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user != null && user.role != UserRole.systemAdmin) {
    final assigned = user.effectiveAssignedStores;
    if (assigned.isNotEmpty) {
      return assigned.first;
    }
  }
  return 1;
});

/// Repository provider for Auth
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockAuthRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteAuthRepository(dio: dio);
});

/// Read call provider fetching available grocery stores for the current session
final storesProvider = FutureProvider<List<Store>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.token.isEmpty) return [];
  final repository = ref.watch(authRepositoryProvider);
  return repository.getStores();
});

/// Filtered list of stores authorized for the currently authenticated user.
/// System Admins see all stores; other roles see only their assigned store(s).
final authorizedStoresProvider = Provider<AsyncValue<List<Store>>>((ref) {
  final user = ref.watch(currentUserProvider);
  final storesAsync = ref.watch(storesProvider);

  if (user == null) {
    return const AsyncValue.data([]);
  }
  if (user.role == UserRole.systemAdmin) {
    return storesAsync;
  }

  final assigned = user.effectiveAssignedStores;
  return storesAsync.whenData((stores) {
    if (assigned.isEmpty) {
      return const [];
    }
    return stores.where((s) => assigned.contains(s.id)).toList(growable: false);
  });
});
