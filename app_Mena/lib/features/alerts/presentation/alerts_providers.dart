import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_alerts_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../catalog/presentation/catalog_providers.dart';
import '../../dashboard/presentation/dashboard_providers.dart';
import '../../messaging/presentation/messaging_providers.dart';
import '../data/repositories/remote_alerts_repository.dart';
import '../domain/models/spoilage_alert.dart';
import '../domain/repositories/alerts_repository.dart';

/// Repository provider for Alerts
final alertsRepositoryProvider = Provider<AlertsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockAlertsRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteAlertsRepository(dio: dio);
});

/// State controller managing active and applied spoilage alerts for the active store.
class AlertsNotifier extends AsyncNotifier<List<SpoilageAlert>> {
  @override
  Future<List<SpoilageAlert>> build() async {
    final user = ref.watch(currentUserProvider);
    final canAccess = user != null &&
        user.token.isNotEmpty &&
        (user.role == UserRole.storeManager || user.role == UserRole.systemAdmin);
    if (!canAccess) return const [];
    final storeId = ref.watch(activeStoreIdProvider);
    final repository = ref.watch(alertsRepositoryProvider);
    return repository.getAlerts(storeId);
  }

  Future<void> acceptMarkdown(SpoilageAlert alert) async {
    final repository = ref.read(alertsRepositoryProvider);
    await repository.acceptMarkdown(alert.id);
  }

  void commitAcceptedLocally(SpoilageAlert alert) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(
        current
            .map(
              (a) => a.id == alert.id
                  ? a.copyWith(
                      status: AlertStatus.accepted,
                      appliedDiscountPct: alert.suggestedDiscountPct,
                    )
                  : a,
            )
            .toList(growable: false),
      );
    }
    ref.invalidate(dashboardMetricsProvider);
    ref.invalidate(productsProvider);
    ref.invalidate(productBatchesProvider(alert.productId));
    ref.invalidate(chatThreadsProvider);
    ref.invalidate(chatMessagesProvider);
  }

  Future<void> dismissAlert(SpoilageAlert alert) async {
    final repository = ref.read(alertsRepositoryProvider);
    await repository.dismiss(alert.batchId ?? alert.id);
  }

  void commitDismissedLocally(SpoilageAlert alert) {
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncValue.data(
        current.where((a) => a.id != alert.id).toList(growable: false),
      );
    }
    ref.invalidate(dashboardMetricsProvider);
  }
}

/// Read/write notifier provider for spoilage alerts in the active store
final alertsProvider = AsyncNotifierProvider<AlertsNotifier, List<SpoilageAlert>>(
  AlertsNotifier.new,
);

/// Active (open) alerts shown on the primary Alerts tab
final activeAlertsProvider = Provider<AsyncValue<List<SpoilageAlert>>>((ref) {
  return ref.watch(alertsProvider).whenData(
        (alerts) => alerts.where((a) => a.status == AlertStatus.open).toList(growable: false),
      );
});

/// Accepted markdown alerts shown on the Applied Markdowns history tab
final appliedMarkdownsProvider = Provider<AsyncValue<List<SpoilageAlert>>>((ref) {
  return ref.watch(alertsProvider).whenData(
        (alerts) => alerts.where((a) => a.status == AlertStatus.accepted).toList(growable: false),
      );
});
