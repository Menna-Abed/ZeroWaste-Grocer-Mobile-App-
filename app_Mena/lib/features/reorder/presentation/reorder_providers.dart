import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_reorder_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../dashboard/presentation/dashboard_providers.dart';
import '../data/repositories/remote_reorder_repository.dart';
import '../domain/models/recommendation.dart';
import '../domain/repositories/reorder_repository.dart';

/// Repository provider for Reorder
final reorderRepositoryProvider = Provider<ReorderRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockReorderRepository(
      currentUserReader: () => ref.read(currentUserProvider),
    );
  }
  final dio = ref.watch(dioProvider);
  return RemoteReorderRepository(dio: dio);
});

bool _canAccessReorder(AppUser? user) =>
    user != null &&
    user.token.isNotEmpty &&
    (user.role == UserRole.storeManager || user.role == UserRole.systemAdmin);

/// Active pending replenishment recommendations for the active store.
class RecommendationsNotifier extends AsyncNotifier<List<Recommendation>> {
  @override
  Future<List<Recommendation>> build() async {
    final user = ref.watch(currentUserProvider);
    if (!_canAccessReorder(user)) return const [];
    final storeId = ref.watch(activeStoreIdProvider);
    final repository = ref.watch(reorderRepositoryProvider);
    final all = await repository.getRecommendations(storeId, null, true);
    return all
        .where((r) => r.status == RecommendationStatus.pending && r.recommendedQty > 0)
        .toList(growable: false);
  }

  Future<bool> approveRequest(ApprovalRequest request) async {
    final repository = ref.read(reorderRepositoryProvider);
    return repository.approve(request);
  }

  /// Moves approved recommendation(s) from Pending to Approved Orders history.
  void commitApprovedLocally(
    List<({Recommendation rec, int finalQty, String? reason})> approvedItems,
  ) {
    final approvedIds = approvedItems.map((e) => e.rec.productId).toSet();
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(
        current.where((r) => !approvedIds.contains(r.productId)).toList(growable: false),
      );
    }

    final now = DateTime.now();
    final delivery = now.add(const Duration(days: 1));
    final historyNotifier = ref.read(approvedOrdersProvider.notifier);
    for (final entry in approvedItems) {
      final hasOverride = entry.reason != null && entry.reason!.trim().isNotEmpty;
      historyNotifier.prependOrder(
        ApprovedOrder(
          orderId: now.microsecondsSinceEpoch % 1000000,
          productId: entry.rec.productId,
          productName: entry.rec.productName,
          category: entry.rec.category,
          quantity: entry.finalQty,
          orderDate: now,
          deliveryDate: delivery,
          status: 'APPROVED',
          reason: hasOverride ? entry.reason!.trim() : 'Approved AI recommendation',
          isManual: false,
        ),
      );
    }
    ref.invalidate(dashboardMetricsProvider);
  }

  Future<void> dismissRequest(int productId) async {
    final storeId = ref.read(activeStoreIdProvider);
    final repository = ref.read(reorderRepositoryProvider);
    await repository.dismiss(storeId, productId);
  }

  /// Removes a dismissed recommendation from Pending state.
  void commitDismissedLocally(int productId) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(
        current.where((r) => r.productId != productId).toList(growable: false),
      );
    }
    ref.invalidate(dashboardMetricsProvider);
  }
}

final recommendationsProvider =
    AsyncNotifierProvider<RecommendationsNotifier, List<Recommendation>>(
  RecommendationsNotifier.new,
);

/// Full SKU replenishment forecast lookup (used by Custom Order AI Guidance).
final storeRecommendationsLookupProvider =
    FutureProvider.autoDispose<List<Recommendation>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessReorder(user)) return const [];
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(reorderRepositoryProvider);
  return repository.getRecommendations(storeId);
});

/// Approved AI and manual on-demand orders history for the active store.
class ApprovedOrdersNotifier extends AsyncNotifier<List<ApprovedOrder>> {
  @override
  Future<List<ApprovedOrder>> build() async {
    final user = ref.watch(currentUserProvider);
    if (!_canAccessReorder(user)) return const [];
    final storeId = ref.watch(activeStoreIdProvider);
    final repository = ref.watch(reorderRepositoryProvider);
    return repository.getApprovedOrders(storeId);
  }

  void prependOrder(ApprovedOrder order) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data([order, ...current]);
    }
  }

  Future<ApprovedOrder> submitCustomOrder(CustomOrderRequest request) async {
    final repository = ref.read(reorderRepositoryProvider);
    final created = await repository.submitCustomOrder(request);
    prependOrder(created);
    ref.invalidate(dashboardMetricsProvider);
    return created;
  }
}

final approvedOrdersProvider =
    AsyncNotifierProvider<ApprovedOrdersNotifier, List<ApprovedOrder>>(
  ApprovedOrdersNotifier.new,
);

/// Local map of override reasons per product ID (productId -> reason string)
final recommendationOverrideReasonsProvider = StateProvider<Map<int, String>>((ref) => {});
