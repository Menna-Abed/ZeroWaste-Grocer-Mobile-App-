import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../dashboard_providers.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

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
                  'Store Dashboard metrics are restricted to Store Managers and Enterprise Admins.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondaryColor, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final metricsAsync = ref.watch(dashboardMetricsProvider);

    return Scaffold(
      
      body: metricsAsync.when(
        data: (metrics) {
          final screenWidth = MediaQuery.of(context).size.width;
          final isWide = screenWidth > 720;

          final kpiCards = [
            _buildKpiCard(
              context: context,
              label: 'Units at Risk',
              value: metrics.unitsAtRisk.toString(),
              icon: Icons.warning_amber_rounded,
              iconColor:
                  metrics.unitsAtRisk > 0 ? AppColors.critical : AppColors.safe,
            ),
            _buildKpiCard(
              context: context,
              label: 'Projected Exposure',
              value: '\$${metrics.projectedExposure.toStringAsFixed(2)}',
              icon: Icons.attach_money_rounded,
              iconColor: AppColors.warning,
            ),
            _buildKpiCard(
              context: context,
              label: 'Pending Orders',
              value: metrics.pendingOrders.toString(),
              icon: Icons.pending_actions_rounded,
              iconColor: AppColors.forestGreen,
            ),
            _buildKpiCard(
              context: context,
              label: 'Kg Saved / CO₂e',
              value: '${metrics.kgSaved} kg',
              subtitle: '${metrics.co2Saved} kg CO₂e',
              icon: Icons.eco_rounded,
              iconColor: AppColors.safe,
            ),
          ];

          return RefreshIndicator(
            color: context.primaryBrand,
            onRefresh: () async {
              return ref.refresh(dashboardMetricsProvider.future);
            },
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 18.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Store Dashboard',
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: context.primaryBrand,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Real-time spoilage & sustainability tracker',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: context.textSecondaryColor,
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      GridView.builder(
                        itemCount: kpiCards.length,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: isWide ? 4 : 2,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent: 142,
                        ),
                        itemBuilder: (context, index) => kpiCards[index],
                      ),
                      const SizedBox(height: 18),
                      // Sustainability Highlights Card
                      Card(
                        elevation: 0,
                        color: context.isDarkMode
                            ? const Color(0xFF131D16)
                            : AppColors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: context.cardBorderColor),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: context.isDarkMode
                                      ? AppColors.darkSurfaceVariant
                                      : AppColors.surfaceVariant,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.energy_savings_leaf_outlined,
                                  color: context.primaryBrand,
                                  size: 24,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Eco-Impact Active',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: context.primaryBrand,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${metrics.kgSaved} kg of food diverted from landfills. Review markdown alerts and daily replenishment to keep waste low.',
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.35,
                                        color: context.textSecondaryColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        loading: () => Center(
          child: CircularProgressIndicator(
            color: context.primaryBrand,
          ),
        ),
        error: (error, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: AppColors.critical,
                ),
                SizedBox(height: 12),
                Text(
                  'Failed to load dashboard metrics',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8),
                Text(
                  error.toString(),
                  style: TextStyle(color: context.textSecondaryColor, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => ref.refresh(dashboardMetricsProvider),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.forestGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKpiCard({
    required BuildContext context,
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
    String? subtitle,
  }) {
    return Card(
      elevation: 0,
      color: context.isDarkMode ? const Color(0xFF131D16) : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: context.cardBorderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 20,
                color: iconColor,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        value,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: context.textColor,
                          letterSpacing: -0.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: iconColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.textSecondaryColor,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
