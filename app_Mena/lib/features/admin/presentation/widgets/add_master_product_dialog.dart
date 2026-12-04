import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../catalog/domain/models/product.dart';
import '../../../catalog/presentation/catalog_providers.dart';
import '../../domain/models/admin_models.dart';
import '../admin_providers.dart';

/// Modal allowing Enterprise Admin to add or edit a SKU in the Global Master Catalog.
class AddMasterProductDialog extends ConsumerStatefulWidget {
  const AddMasterProductDialog({super.key, this.existingItem});

  final MasterProductItem? existingItem;

  @override
  ConsumerState<AddMasterProductDialog> createState() =>
      _AddMasterProductDialogState();
}

class _AddMasterProductDialogState
    extends ConsumerState<AddMasterProductDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _skuController = TextEditingController();
  final _costController = TextEditingController(text: '1.50');
  final _priceController = TextEditingController(text: '3.49');

  ProductCategory _category = ProductCategory.produce;
  bool _isSaving = false;
  String? _error;

  bool get _isEditing => widget.existingItem != null;

  @override
  void initState() {
    super.initState();
    final item = widget.existingItem;
    if (item != null) {
      _nameController.text = item.name;
      _skuController.text = item.sku;
      _costController.text = item.unitCost.toStringAsFixed(2);
      _priceController.text = item.unitPrice.toStringAsFixed(2);
      _category = item.category;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _skuController.dispose();
    _costController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    final messenger = ScaffoldMessenger.of(context);
    try {
      final repo = ref.read(adminRepositoryProvider);
      final MasterProductItem saved;
      if (_isEditing) {
        saved = await repo.updateMasterProduct(
          widget.existingItem!.id,
          sku: _skuController.text.trim().toUpperCase(),
          name: _nameController.text.trim(),
          category: _category,
          unitCost: double.parse(_costController.text.trim()),
          unitPrice: double.parse(_priceController.text.trim()),
          shelfLifeDays: widget.existingItem!.shelfLifeDays,
          safetyStock: widget.existingItem!.safetyStock,
        );
      } else {
        saved = await repo.createMasterProduct(
          sku: _skuController.text.trim().toUpperCase(),
          name: _nameController.text.trim(),
          category: _category,
          unitCost: double.parse(_costController.text.trim()),
          unitPrice: double.parse(_priceController.text.trim()),
          shelfLifeDays: 7,
          safetyStock: 10,
        );
      }

      ref.invalidate(masterCatalogProvider);
      ref.invalidate(productsProvider);
      if (!mounted) return;
      Navigator.of(context).pop(saved);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _isEditing
                ? 'Updated "${saved.name}" (${saved.sku}) in Master Catalog'
                : 'Added "${saved.name}" (${saved.sku}) to Master Catalog',
          ),
          backgroundColor: AppColors.safe,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Icon(
            _isEditing ? Icons.edit_note_rounded : Icons.add_box_rounded,
            color: context.primaryBrand,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _isEditing ? 'Edit Master Product' : 'Add Global Master SKU',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameController,
                  enabled: !_isSaving,
                  decoration: const InputDecoration(
                    labelText: 'Product Name',
                    hintText: 'e.g., Organic Dragon Fruit',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _skuController,
                        enabled: !_isSaving,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'SKU Code',
                          hintText: 'PRD-MNG-16',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<ProductCategory>(
                        initialValue: _category,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                          border: OutlineInputBorder(),
                        ),
                        items: ProductCategory.values
                            .map(
                              (cat) => DropdownMenuItem(
                                value: cat,
                                child: Text(
                                  '${cat.name[0].toUpperCase()}${cat.name.substring(1)}',
                                ),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: _isSaving
                            ? null
                            : (val) {
                                if (val != null) {
                                  setState(() => _category = val);
                                }
                              },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _costController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Unit Cost (\$)',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final d = double.tryParse(v?.trim() ?? '');
                          return (d == null || d <= 0) ? '> 0' : null;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _priceController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Default Price (\$)',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) {
                          final d = double.tryParse(v?.trim() ?? '');
                          return (d == null || d <= 0) ? '> 0' : null;
                        },
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: context.criticalColor, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.forestGreen,
            foregroundColor: Colors.white,
          ),
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_isEditing ? 'Save Changes' : 'Add Product'),
        ),
      ],
    );
  }
}
