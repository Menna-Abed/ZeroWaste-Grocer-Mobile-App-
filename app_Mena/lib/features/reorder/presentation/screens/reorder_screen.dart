import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/domain/models/app_user.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../catalog/domain/models/product.dart';
import '../../domain/models/recommendation.dart';
import '../reorder_providers.dart';
import '../widgets/custom_order_dialog.dart';
import '../widgets/recommendation_card.dart';

class ReorderScreen extends ConsumerWidget {
  const ReorderScreen({super.key});

  Color _getCategoryColor(ProductCategory category, bool isDark) {
    if (isDark) {
      switch (category) {
        case ProductCategory.produce:
          return AppColors.catProduce;
        case ProductCategory.dairy:
          return AppColors.catDairy;
        case ProductCategory.bakery:
          return AppColors.catBakery;
        case ProductCategory.butchery:
          return AppColors.catMeat;
      }
    }
    switch (category) {
      case ProductCategory.produce:
        return const Color(0xFF2E7D32);
      case ProductCategory.dairy:
        return const Color(0xFF0288D1);
      case ProductCategory.bakery:
        return const Color(0xFFE65100);
      case ProductCategory.butchery:
        return const Color(0xFFC2185B);
    }
  }

  String _getCategoryName(ProductCategory category) {
    switch (category) {
      case ProductCategory.produce:
        return 'Produce';
      case ProductCategory.dairy:
        return 'Dairy';
      case ProductCategory.bakery:
        return 'Bakery';
      case ProductCategory.butchery:
        return 'Butchery';
    }
  }

  Future<void> _handleApproveAll(
    BuildContext context,
    WidgetRef ref,
    int storeId,
    List<Recommendation> pendingRecommendations,
  ) async {
    try {
      final notifier = ref.read(recommendationsProvider.notifier);
      final request = ApprovalRequest(
        storeId: storeId,
        items: pendingRecommendations.map((r) {
          return ApprovalItem(
            productId: r.productId,
            finalQty: r.recommendedQty,
            overrideReason: null,
          );
        }).toList(),
      );

      final success = await notifier.approveRequest(request);

      if (context.mounted && success) {
        notifier.commitApprovedLocally(
          pendingRecommendations
              .map((r) => (rec: r, finalQty: r.recommendedQty, reason: null))
              .toList(growable: false),
        );

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Approved all ${pendingRecommendations.length} pending recommendations',
            ),
            backgroundColor: AppColors.safe,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to approve all: $e'),
            backgroundColor: AppColors.critical,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _openCustomOrderModal(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => const CustomOrderDialog(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user != null && (user.role == UserRole.inventoryAuditor || user.role == UserRole.inventoryClerk)) {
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
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: context.primaryBrand),
                ),
                const SizedBox(height: 8),
                Text(
                  'Replenishment reorder recommendations and purchase approvals are restricted to Store Managers and System Administrators.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondaryColor, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final recommendationsAsync = ref.watch(recommendationsProvider);
    final approvedOrdersAsync = ref.watch(approvedOrdersProvider);
    final activeStoreId = ref.watch(activeStoreIdProvider);
    final isManager = user?.role == UserRole.storeManager;

    final pendingList = recommendationsAsync.valueOrNull ?? const <Recommendation>[];
    final historyList = approvedOrdersAsync.valueOrNull ?? const <ApprovedOrder>[];

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Action Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'AI Replenishment',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: context.primaryBrand,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Daily AI purchase suggestions & manual orders',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.textSecondaryColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isManager) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _openCustomOrderModal(context),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.primaryBrand,
                                side: BorderSide(color: context.primaryBrand),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                minimumSize: const Size(0, 38),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text(
                                'Request Custom Order',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (pendingList.isNotEmpty)
                              ElevatedButton.icon(
                                onPressed: () => _handleApproveAll(
                                  context,
                                  ref,
                                  activeStoreId,
                                  pendingList,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.forestGreen,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  minimumSize: const Size(0, 38),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  elevation: 0,
                                ),
                                icon: const Icon(Icons.done_all_rounded, size: 17),
                                label: Text(
                                  'Approve All (${pendingList.length})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                // 2-Tab Selector: Pending vs Approved Orders
                Container(
                  decoration: BoxDecoration(
                    color: context.surfaceColor,
                    border: Border(
                      top: BorderSide(color: context.cardBorderColor),
                      bottom: BorderSide(color: context.cardBorderColor),
                    ),
                  ),
                  child: TabBar(
                    labelColor: context.primaryBrand,
                    unselectedLabelColor: context.textSecondaryColor,
                    indicatorColor: context.primaryBrand,
                    indicatorWeight: 2.5,
                    dividerColor: Colors.transparent,
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    tabs: [
                      Tab(text: 'Pending (${pendingList.length})'),
                      Tab(text: 'Approved Orders (${historyList.length})'),
                    ],
                  ),
                ),

                Expanded(
                  child: TabBarView(
                    children: [
                      // Tab 1: Pending AI Recommendations
                      _buildPendingTab(context, ref, recommendationsAsync),
                      // Tab 2: Approved Orders History
                      _buildApprovedOrdersTab(context, ref, approvedOrdersAsync),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPendingTab(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<Recommendation>> recommendationsAsync,
  ) {
    return recommendationsAsync.when(
      data: (pending) {
        final Map<ProductCategory, List<Recommendation>> grouped = {};
        for (final rec in pending) {
          grouped.putIfAbsent(rec.category, () => []).add(rec);
        }

        const orderedCategories = [
          ProductCategory.produce,
          ProductCategory.dairy,
          ProductCategory.bakery,
          ProductCategory.butchery,
        ];

        return RefreshIndicator(
          color: context.primaryBrand,
          onRefresh: () => ref.refresh(recommendationsProvider.future),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: pending.isEmpty
                ? ListView(
                    key: const ValueKey('pending_empty'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(32),
                    children: [
                      const SizedBox(height: 48),
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 56,
                        color: context.safeColor,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'All recommendations processed',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Approved orders appear in the Approved Orders tab. Use Request Custom Order anytime for manual SKUs.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: context.textSecondaryColor),
                      ),
                    ],
                  )
                : ListView(
                    key: const ValueKey('pending_list'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(top: 8, bottom: 28),
                    children: [
                      for (final category in orderedCategories)
                        if (grouped.containsKey(category) && grouped[category]!.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: _getCategoryColor(category, context.isDarkMode),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _getCategoryName(category).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                    color: _getCategoryColor(category, context.isDarkMode),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '(${grouped[category]!.length})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.textSecondaryColor,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Divider(
                                    color: context.dividerColor,
                                    thickness: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final rec in grouped[category]!)
                            RecommendationCard(
                              key: ValueKey('rec_${rec.productId}'),
                              recommendation: rec,
                            ),
                        ],
                    ],
                  ),
          ),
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
              Icon(Icons.error_outline_rounded, size: 48, color: context.criticalColor),
              const SizedBox(height: 12),
              Text(
                'Failed to load replenishment recommendations',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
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
                onPressed: () => ref.refresh(recommendationsProvider),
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
    );
  }

  Widget _buildApprovedOrdersTab(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<ApprovedOrder>> ordersAsync,
  ) {
    final dateFmt = DateFormat('MMM dd, yyyy');

    return ordersAsync.when(
      data: (orders) {
        return RefreshIndicator(
          color: context.primaryBrand,
          onRefresh: () => ref.refresh(approvedOrdersProvider.future),
          child: orders.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(32),
                  children: [
                    const SizedBox(height: 48),
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 56,
                      color: context.textSecondaryColor,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'No approved orders yet',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Approved AI recommendations and custom orders will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: context.textSecondaryColor),
                    ),
                  ],
                )
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: orders.length,
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    final catColor = _getCategoryColor(order.category, context.isDarkMode);

                    return Card(
                      elevation: 0,
                      color: context.surfaceColor,
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: context.cardBorderColor),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Text(
                                    order.productName,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: context.textColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.safe.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: AppColors.safe.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.check_circle_rounded,
                                        color: AppColors.safe,
                                        size: 14,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Approved ✓',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.safe,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: catColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _getCategoryName(order.category),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: catColor,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (order.isManual
                                            ? AppColors.forestGreen
                                            : context.textSecondaryColor)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    order.isManual ? 'Manual Order' : 'AI Approved',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: order.isManual
                                          ? context.primaryBrand
                                          : context.textSecondaryColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Order: ${order.quantity} units',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: context.primaryBrand,
                                  ),
                                ),
                                Text(
                                  'Delivery: ${dateFmt.format(order.deliveryDate)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.textSecondaryColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              order.reason,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.textSecondaryColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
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
              Icon(Icons.error_outline_rounded, size: 48, color: context.criticalColor),
              const SizedBox(height: 12),
              Text('Failed to load approved orders: $error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => ref.refresh(approvedOrdersProvider),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
