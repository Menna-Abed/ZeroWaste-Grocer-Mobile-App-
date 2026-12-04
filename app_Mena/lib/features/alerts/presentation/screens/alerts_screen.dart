import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../notifications/presentation/notifications_providers.dart';
import '../../domain/models/spoilage_alert.dart';
import '../alerts_providers.dart';
import '../widgets/alert_card.dart';

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user != null &&
        user.role != UserRole.storeManager &&
        user.role != UserRole.systemAdmin) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shield_outlined, size: 64, color: context.textSecondaryColor),
                const SizedBox(height: 16),
                Text(
                  'Access Restricted',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: context.primaryBrand,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Spoilage markdown alerts are restricted to Store Managers and Enterprise Admins.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondaryColor, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final alertsAsync = ref.watch(alertsProvider);
    final openAlerts = ref.watch(activeAlertsProvider).valueOrNull ?? const <SpoilageAlert>[];
    final appliedAlerts = ref.watch(appliedMarkdownsProvider).valueOrNull ?? const <SpoilageAlert>[];

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: context.surfaceColor,
                  child: TabBar(
                    labelColor: context.primaryBrand,
                    unselectedLabelColor: context.textSecondaryColor,
                    indicatorColor: context.primaryBrand,
                    indicatorWeight: 2.5,
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    tabs: [
                      Tab(text: 'Active Alerts (${openAlerts.length})'),
                      Tab(text: 'Applied Markdowns (${appliedAlerts.length})'),
                    ],
                  ),
                ),
                Expanded(
                  child: alertsAsync.when(
                    data: (_) {
                      return TabBarView(
                        children: [
                          _buildActiveAlertsTab(context, ref, openAlerts, appliedAlerts.length),
                          _buildAppliedMarkdownsTab(context, ref, appliedAlerts),
                        ],
                      );
                    },
                    loading: () => const Center(
                      child: CircularProgressIndicator(color: AppColors.forestGreen),
                    ),
                    error: (error, _) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 48,
                              color: context.criticalColor,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Failed to load spoilage alerts',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              error.toString(),
                              style: TextStyle(color: context.textSecondaryColor, fontSize: 13),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 18),
                            ElevatedButton.icon(
                              onPressed: () => ref.refresh(alertsProvider),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.forestGreen,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveAlertsTab(
    BuildContext context,
    WidgetRef ref,
    List<SpoilageAlert> openAlerts,
    int appliedCount,
  ) {
    final activeAlertsCount = openAlerts.length;
    final unitsAtRisk = openAlerts.fold<int>(0, (sum, a) => sum + a.remainingQty);
    final headerText = appliedCount > 0
        ? '$activeAlertsCount active alerts · $unitsAtRisk units at risk · $appliedCount applied'
        : '$activeAlertsCount active alerts · $unitsAtRisk units at risk';

    return RefreshIndicator(
      color: context.primaryBrand,
      onRefresh: () async {
        final user = ref.read(currentUserProvider);
        if (user?.role == UserRole.storeManager) {
          await markAllReadForStore(ref);
        }
        return ref.refresh(alertsProvider.future);
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: openAlerts.isEmpty
            ? ListView(
                key: const ValueKey('alerts_empty'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(24.0),
                children: [
                  const SizedBox(height: 56),
                  Icon(
                    Icons.notifications_off_outlined,
                    size: 48,
                    color: context.textSecondaryColor,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'No active spoilage alerts',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: context.textColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'All remaining batches are within safe expiration windows. Applied markdowns can be reviewed in the Applied Markdowns tab.',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.textSecondaryColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              )
            : ListView.builder(
                key: const ValueKey('alerts_active_list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: 14, bottom: 28),
                itemCount: openAlerts.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: (activeAlertsCount > 0 ? AppColors.warning : AppColors.safe)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(
                              Icons.notifications_active_rounded,
                              size: 18,
                              color: activeAlertsCount > 0 ? AppColors.warning : AppColors.safe,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              headerText,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final alert = openAlerts[index - 1];
                  return AlertCard(
                    key: ValueKey('alert_${alert.id}'),
                    alert: alert,
                  );
                },
              ),
      ),
    );
  }

  Widget _buildAppliedMarkdownsTab(
    BuildContext context,
    WidgetRef ref,
    List<SpoilageAlert> appliedAlerts,
  ) {
    return RefreshIndicator(
      color: context.primaryBrand,
      onRefresh: () => ref.refresh(alertsProvider.future),
      child: appliedAlerts.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24.0),
              children: [
                const SizedBox(height: 56),
                Icon(
                  Icons.local_offer_outlined,
                  size: 48,
                  color: context.textSecondaryColor,
                ),
                const SizedBox(height: 14),
                Text(
                  'No applied markdowns yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Accepted dynamic markdown discounts will appear here for store audit tracking.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: context.textSecondaryColor),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 12, bottom: 28),
              itemCount: appliedAlerts.length,
              itemBuilder: (context, index) {
                final alert = appliedAlerts[index];
                return AlertCard(
                  key: ValueKey('applied_alert_${alert.id}'),
                  alert: alert,
                );
              },
            ),
    );
  }
}
