import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../catalog/domain/models/product.dart';
import '../../../catalog/presentation/catalog_providers.dart';
import '../../domain/models/recommendation.dart';
import '../reorder_providers.dart';

/// Modal dialog enabling Store Managers to submit a manual on-demand order
/// for any SKU in the branch's catalog.
class CustomOrderDialog extends ConsumerStatefulWidget {
  const CustomOrderDialog({super.key});

  @override
  ConsumerState<CustomOrderDialog> createState() => _CustomOrderDialogState();
}

class _CustomOrderDialogState extends ConsumerState<CustomOrderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController(text: '10');
  final _notesController = TextEditingController();

  Product? _selectedProduct;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _qtyController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _adjustQty(int delta) {
    final current = int.tryParse(_qtyController.text.trim()) ?? 0;
    final next = (current + delta).clamp(1, 9999);
    setState(() {
      _qtyController.text = next.toString();
    });
  }

  Widget _buildAiGuidanceSection(
    Product selected,
    AsyncValue<List<Recommendation>> forecastsAsync,
  ) {
    final matchingRec = forecastsAsync.valueOrNull
        ?.where((r) => r.productId == selected.id)
        .firstOrNull;
    final aiAccent = context.isDarkMode
        ? const Color(0xFFCE93D8)
        : const Color(0xFF6A1B9A);
    final stockColor = _stockColor(selected, context);

    final int predictedDemand = matchingRec?.predictedDemand ??
        (selected.currentStock > 0 ? selected.currentStock : 10);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.isDarkMode
                ? AppColors.darkSurfaceVariant
                : AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.cardBorderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 16,
                    color: aiAccent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'AI Demand Guidance',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: aiAccent,
                      ),
                    ),
                  ),
                  if (predictedDemand > 0)
                    TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () {
                              setState(() {
                                _qtyController.text =
                                    predictedDemand.toString();
                              });
                            },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Use AI Qty',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildGuidanceMetric(
                      label: 'Current Stock',
                      value: '${selected.currentStock} units',
                      valueColor: stockColor,
                    ),
                  ),
                  Container(
                    height: 28,
                    width: 1,
                    color: context.dividerColor,
                  ),
                  Expanded(
                    child: _buildGuidanceMetric(
                      label: 'AI Prediction',
                      value: '$predictedDemand units',
                      valueColor: aiAccent,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _qtyController,
          builder: (context, value, _) {
            final entered = int.tryParse(value.text.trim()) ?? 0;
            final projectedTotal = selected.currentStock + entered;
            if (entered <= 0 || projectedTotal <= predictedDemand) {
              return const SizedBox.shrink();
            }
            final excess = projectedTotal - predictedDemand;
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: AppColors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Overstock warning: +$excess units above AI prediction ($predictedDemand).',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: context.warningColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildGuidanceMetric({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: valueColor,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: context.textSecondaryColor,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Color _stockColor(Product p, BuildContext context) {
    if (p.currentStock <= 5) return context.criticalColor;
    if (p.currentStock <= 12) return context.warningColor;
    return context.safeColor;
  }

  Future<void> _submitOrder() async {
    if (!_formKey.currentState!.validate() || _selectedProduct == null) {
      return;
    }

    final quantity = int.parse(_qtyController.text.trim());
    final storeId = ref.read(activeStoreIdProvider);
    final product = _selectedProduct!;
    final notes = _notesController.text.trim();

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await ref.read(approvedOrdersProvider.notifier).submitCustomOrder(
            CustomOrderRequest(
              storeId: storeId,
              productId: product.id,
              quantity: quantity,
              notes: notes.isEmpty ? null : notes,
            ),
          );

      if (!mounted) return;
      _qtyController.clear();
      _notesController.clear();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Custom order submitted for ${product.name} ($quantity units)'),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final productsAsync = ref.watch(productsProvider);
    final forecastsAsync = ref.watch(storeRecommendationsLookupProvider);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(Icons.add_shopping_cart_rounded, color: context.primaryBrand),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Request Custom Order',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: productsAsync.when(
          data: (products) {
            if (products.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No catalog SKUs available for this branch.'),
              );
            }

            _selectedProduct ??= products.first;
            final selected = products.firstWhere(
              (p) => p.id == _selectedProduct!.id,
              orElse: () => products.first,
            );
            _selectedProduct = selected;

            return Form(
              key: _formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Select Branch SKU',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.textSecondaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<Product>(
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      items: products.map((product) {
                        return DropdownMenuItem<Product>(
                          value: product,
                          child: Text(
                            '${product.name} (${product.sku})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: _isSubmitting
                          ? null
                          : (product) {
                              if (product != null) {
                                setState(() => _selectedProduct = product);
                              }
                            },
                    ),
                    const SizedBox(height: 12),

                    // Streamlined AI Prediction + Stock Summary
                    _buildAiGuidanceSection(selected, forecastsAsync),
                    const SizedBox(height: 14),

                    Text(
                      'Order Quantity',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.textSecondaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        IconButton(
                          onPressed: _isSubmitting ? null : () => _adjustQty(-1),
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                          color: context.primaryBrand,
                        ),
                        Expanded(
                          child: TextFormField(
                            controller: _qtyController,
                            enabled: !_isSubmitting,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                            decoration: const InputDecoration(
                              hintText: 'e.g., 20',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) {
                                return 'Enter quantity';
                              }
                              final parsed = int.tryParse(val.trim());
                              if (parsed == null || parsed <= 0) {
                                return 'Must be greater than 0';
                              }
                              return null;
                            },
                          ),
                        ),
                        IconButton(
                          onPressed: _isSubmitting ? null : () => _adjustQty(1),
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          color: context.primaryBrand,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: _notesController,
                      enabled: !_isSubmitting,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Order Note (Optional)',
                        hintText: 'e.g., Local weekend event demand',
                        border: OutlineInputBorder(),
                      ),
                    ),

                    if (_errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.critical.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.critical.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(color: context.criticalColor, fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.forestGreen),
            ),
          ),
          error: (error, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'Failed to load branch catalog: $error',
              style: TextStyle(color: context.criticalColor),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: Text('Cancel', style: TextStyle(color: context.textSecondaryColor)),
        ),
        ElevatedButton(
          onPressed: (_isSubmitting || !productsAsync.hasValue || productsAsync.value!.isEmpty)
              ? null
              : _submitOrder,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.forestGreen,
            foregroundColor: Colors.white,
          ),
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Submit Order'),
        ),
      ],
    );
  }
}
