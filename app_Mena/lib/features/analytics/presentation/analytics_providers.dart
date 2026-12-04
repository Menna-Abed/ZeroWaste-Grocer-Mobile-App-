import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_analytics_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/repositories/remote_analytics_repository.dart';
import '../domain/models/waste_metrics.dart';
import '../domain/repositories/analytics_repository.dart';

/// Repository provider for Analytics
final analyticsRepositoryProvider = Provider<AnalyticsRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockAnalyticsRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteAnalyticsRepository(dio: dio);
});

bool _canAccessAnalytics(AppUser? user) {
  return user != null &&
      user.token.isNotEmpty &&
      (user.role == UserRole.storeManager || user.role == UserRole.systemAdmin);
}

/// Read call provider for overall waste metrics in the active store
final analyticsMetricsProvider = FutureProvider<WasteMetrics>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAnalytics(user)) {
    return const WasteMetrics(
      unitsAtRisk: 0,
      projectedExposure: 0,
      pendingOrders: 0,
      kgSaved: 0,
      co2Saved: 0,
    );
  }
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(analyticsRepositoryProvider);
  return repository.getMetrics(storeId);
});

/// Read call provider for 30-day actual vs predicted sales series
final analyticsSalesSeriesProvider = FutureProvider<List<SalesPoint>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAnalytics(user)) return const [];
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(analyticsRepositoryProvider);
  return repository.getSalesSeries(storeId);
});

/// Read call provider for waste breakdown across categories
final analyticsCategoryWasteProvider = FutureProvider<List<CategoryWaste>>((ref) async {
  final user = ref.watch(currentUserProvider);
  if (!_canAccessAnalytics(user)) return const [];
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(analyticsRepositoryProvider);
  return repository.getCategoryWaste(storeId);
});

// Aliases for backwards compatibility
final salesSeriesProvider = analyticsSalesSeriesProvider;
final categoryWasteProvider = analyticsCategoryWasteProvider;
