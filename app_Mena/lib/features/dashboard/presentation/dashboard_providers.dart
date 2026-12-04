import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/mock/repositories/mock_dashboard_repository.dart';
import '../../../core/network/dio_client.dart';
import '../../analytics/domain/models/waste_metrics.dart';
import '../../auth/domain/models/app_user.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/repositories/remote_dashboard_repository.dart';
import '../domain/repositories/dashboard_repository.dart';

/// Repository provider for Dashboard
final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.useMockData) {
    return MockDashboardRepository();
  }
  final dio = ref.watch(dioProvider);
  return RemoteDashboardRepository(dio: dio);
});

/// Read call provider for high-level dashboard summary metrics in the active store
final dashboardMetricsProvider = FutureProvider<WasteMetrics>((ref) async {
  final user = ref.watch(currentUserProvider);
  final canAccess = user != null &&
      user.token.isNotEmpty &&
      (user.role == UserRole.storeManager || user.role == UserRole.systemAdmin);
  if (!canAccess) {
    return const WasteMetrics(
      unitsAtRisk: 0,
      projectedExposure: 0,
      pendingOrders: 0,
      kgSaved: 0,
      co2Saved: 0,
    );
  }
  final storeId = ref.watch(activeStoreIdProvider);
  final repository = ref.watch(dashboardRepositoryProvider);
  return repository.getSummary(storeId);
});

/// Alias for backwards compatibility
final dashboardSummaryProvider = dashboardMetricsProvider;
