import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../catalog/domain/models/product.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';
import 'add_master_product_dialog.dart';

/// Dedicated Global Master Catalog browser & curator inside the Admin Control Hub.
class MasterCatalogTab extends ConsumerStatefulWidget {
  const MasterCatalogTab({super.key});

  @override
  ConsumerState<MasterCatalogTab> createState() => _MasterCatalogTabState();
}

class _MasterCatalogTabState extends ConsumerState<MasterCatalogTab> {
  ProductCategory? _selectedCategory;

  Color _catColor(ProductCategory category) {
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

  Future<void> _confirmDeleteMasterSku(
    BuildContext context,
    MasterProductItem item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Master SKU?'),
        content: Text(
          'Remove "${item.name}" (${item.sku}) from the Global Master Catalog? Existing branch stock records will remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.critical,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(this.context);
    try {
      await ref.read(adminRepositoryProvider).deleteMasterProduct(item.id);
      ref.invalidate(masterCatalogProvider);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Removed "${item.name}" (${item.sku}) from Master Catalog'),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Failed to delete SKU: $e'),
          backgroundColor: AppColors.critical,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final masterAsync = ref.watch(masterCatalogProvider);

    return RefreshIndicator(
      onRefresh: () => ref.refresh(masterCatalogProvider.future),
      child: masterAsync.when(
        data: (items) {
          final filtered = _selectedCategory == null
              ? items
              : items
                  .where((i) => i.category == _selectedCategory)
                  .toList(growable: false);

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Global Master Catalog',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${items.length} enterprise SKUs available for branch assignment',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.textSecondaryColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      showDialog<void>(
                        context: context,
                        builder: (_) => const AddMasterProductDialog(),
                      );
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Global SKU'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.forestGreen,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _selectedCategory == null,
                      onSelected: (_) => setState(() => _selectedCategory = null),
                    ),
                    const SizedBox(width: 8),
                    ...ProductCategory.values.map(
                      (cat) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            '${cat.name[0].toUpperCase()}${cat.name.substring(1)}',
                          ),
                          selected: _selectedCategory == cat,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: Text('No SKUs match this category.')),
                )
              else
                ...filtered.map(
                  (item) => Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: context.cardBorderColor),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 44,
                            decoration: BoxDecoration(
                              color: _catColor(item.category),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      item.sku,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.textSecondaryColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Price: \$${item.unitPrice.toStringAsFixed(2)} (Cost: \$${item.unitCost.toStringAsFixed(2)})',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: context.textSecondaryColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Edit Master SKU',
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            color: context.primaryBrand,
                            onPressed: () {
                              showDialog<void>(
                                context: context,
                                builder: (_) => AddMasterProductDialog(
                                  existingItem: item,
                                ),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: 'Delete Master SKU',
                            icon: const Icon(Icons.delete_outline_rounded, size: 20),
                            color: context.criticalColor,
                            onPressed: () => _confirmDeleteMasterSku(context, item),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(
            'Error loading master catalog: $e',
            style: TextStyle(color: context.criticalColor),
          ),
        ),
      ),
    );
  }
}
