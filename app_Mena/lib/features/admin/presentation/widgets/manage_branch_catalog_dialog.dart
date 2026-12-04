import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../catalog/presentation/catalog_providers.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';

/// Modal allowing Enterprise Admin to add SKUs from the Global Master Catalog
/// or remove existing items from a specific branch assortment.
class ManageBranchCatalogDialog extends ConsumerStatefulWidget {
  const ManageBranchCatalogDialog({
    super.key,
    required this.branch,
  });

  final AdminBranchSummary branch;

  @override
  ConsumerState<ManageBranchCatalogDialog> createState() =>
      _ManageBranchCatalogDialogState();
}

class _ManageBranchCatalogDialogState
    extends ConsumerState<ManageBranchCatalogDialog> {
  String _searchQuery = '';
  int? _busyMasterId;
  int? _busyProductId;

  Future<void> _addProduct(MasterProductItem item) async {
    setState(() => _busyMasterId = item.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(adminRepositoryProvider)
          .addMasterProductToBranch(widget.branch.id, item.id);
      ref.invalidate(branchCatalogProvider(widget.branch.id));
      ref.invalidate(adminBranchesProvider);
      ref.invalidate(adminGlobalAnalyticsProvider);
      ref.invalidate(productsProvider);

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Added "${item.name}" to ${widget.branch.name}'),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to add SKU: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyMasterId = null);
    }
  }

  Future<void> _removeProduct(BranchCatalogItem item) async {
    setState(() => _busyProductId = item.productId);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(adminRepositoryProvider)
          .removeProductFromBranch(widget.branch.id, item.productId);
      ref.invalidate(branchCatalogProvider(widget.branch.id));
      ref.invalidate(adminBranchesProvider);
      ref.invalidate(adminGlobalAnalyticsProvider);
      ref.invalidate(productsProvider);

      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Removed "${item.name}" from ${widget.branch.name}'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to remove SKU: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _busyProductId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = ref.watch(branchCatalogProvider(widget.branch.id));

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(Icons.tune_rounded, color: context.primaryBrand),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Manage Branch Catalog',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  widget.branch.name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.normal,
                    color: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        height: 440,
        child: overviewAsync.when(
          data: (overview) {
            final q = _searchQuery.trim().toLowerCase();
            final assigned = overview.assignedItems
                .where((i) =>
                    q.isEmpty ||
                    i.name.toLowerCase().contains(q) ||
                    i.sku.toLowerCase().contains(q))
                .toList(growable: false);
            final available = overview.availableMasterItems
                .where((m) =>
                    q.isEmpty ||
                    m.name.toLowerCase().contains(q) ||
                    m.sku.toLowerCase().contains(q))
                .toList(growable: false);

            return DefaultTabController(
              length: 2,
              child: Column(
                children: [
                  TextField(
                    onChanged: (val) => setState(() => _searchQuery = val),
                    decoration: const InputDecoration(
                      hintText: 'Filter by product name or SKU...',
                      prefixIcon: Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TabBar(
                    labelColor: context.primaryBrand,
                    unselectedLabelColor: context.textSecondaryColor,
                    indicatorColor: context.primaryBrand,
                    tabs: [
                      Tab(text: 'In Branch (${overview.assignedItems.length})'),
                      Tab(
                          text:
                              'Master Catalog (${overview.availableMasterItems.length})'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: TabBarView(
                      children: [
                        // Tab 1: Active branch SKUs (Remove action)
                        assigned.isEmpty
                            ? Center(
                                child: Text(
                                  'No matching products assigned to this branch.',
                                  style: TextStyle(
                                      color: context.textSecondaryColor),
                                  textAlign: TextAlign.center,
                                ),
                              )
                            : ListView.separated(
                                itemCount: assigned.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, idx) {
                                  final item = assigned[idx];
                                  final isBusy =
                                      _busyProductId == item.productId;
                                  return ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      item.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      '${item.sku} • ${item.category.name.toUpperCase()} • Stock: ${item.currentStock}',
                                    ),
                                    trailing: isBusy
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : TextButton.icon(
                                            onPressed: () =>
                                                _removeProduct(item),
                                            icon: Icon(
                                              Icons
                                                  .remove_circle_outline_rounded,
                                              size: 16,
                                              color: context.criticalColor,
                                            ),
                                            label: Text(
                                              'Remove',
                                              style: TextStyle(
                                                color: context.criticalColor,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                  );
                                },
                              ),

                        // Tab 2: Master Catalog SKUs available to add
                        available.isEmpty
                            ? Center(
                                child: Text(
                                  'All Master Catalog SKUs are already active in this branch.',
                                  style: TextStyle(
                                      color: context.textSecondaryColor),
                                  textAlign: TextAlign.center,
                                ),
                              )
                            : ListView.separated(
                                itemCount: available.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, idx) {
                                  final master = available[idx];
                                  final isBusy = _busyMasterId == master.id;
                                  return ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text(
                                      master.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: Text(
                                      '${master.sku} • \$${master.unitPrice.toStringAsFixed(2)} • ${master.shelfLifeDays}d shelf life',
                                    ),
                                    trailing: isBusy
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : ElevatedButton.icon(
                                            onPressed: () =>
                                                _addProduct(master),
                                            icon: const Icon(Icons.add_rounded,
                                                size: 16),
                                            label: const Text('Add'),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  AppColors.forestGreen,
                                              foregroundColor: Colors.white,
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                          ),
                                  );
                                },
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Text(
              'Failed to load branch catalog: $e',
              style: TextStyle(color: context.criticalColor),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
