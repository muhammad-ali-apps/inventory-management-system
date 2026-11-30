import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';

/// Add / Edit Product dialog tailored strictly for Mobile & Laptop Accessories.
///
/// Sections:
/// A. Basic Information (Name, Image, Category, Brand, Unit)
/// B. Compatibility (Device Type: Mobile / Laptop / Universal, Compatible Brands,
///    Multi-select Compatible Models with inline creation)
/// C. Specifications (Category-relevant optional attributes)
/// D. Identification & Optional Sellable Variants (SKU, Barcode, per-variant SKU/stock)
/// E. Inventory (Current Qty, Min Stock, Max Stock)
/// F. Pricing (Purchase Price, Selling Price, Live Estimated Margin)
/// G. Notes
class ProductFormDialog extends StatefulWidget {
  final Product? product; // null for add, non-null for edit
  final VoidCallback onSaved;

  const ProductFormDialog({super.key, this.product, required this.onSaved});

  static Future<void> show(
    BuildContext context, {
    Product? product,
    required VoidCallback onSaved,
  }) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          ProductFormDialog(product: product, onSaved: onSaved),
    );
  }

  @override
  _ProductFormDialogState createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<ProductFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();

  // A. Basic Info controllers
  late TextEditingController _nameController;
  late TextEditingController _brandController;
  String? _selectedCategory;
  String _selectedUnit = 'Pcs';
  String? _imagePath;

  // B. Compatibility state
  String _deviceType = 'universal'; // 'mobile', 'laptop', 'universal'
  List<AccessoryCategory> _categories = [];
  List<DeviceBrand> _allDeviceBrands = [];
  List<DeviceModel> _allDeviceModels = [];
  final Set<int> _selectedBrandFilterIds = {};
  final Set<int> _selectedModelIds = {};
  String _modelSearchQuery = '';

  // C. Structured optional specification controllers
  late TextEditingController _connectorCtrl;
  late TextEditingController _wattageCtrl;
  late TextEditingController _cableLengthCtrl;
  late TextEditingController _colorCtrl;
  late TextEditingController _capacityCtrl;
  late TextEditingController _materialCtrl;
  late TextEditingController _warrantyCtrl;
  bool _showAllSpecFields = false;

  // D. Identification & sellable variants
  late TextEditingController _skuController;
  late TextEditingController _barcodeController;
  List<SellableProductVariant> _sellableVariants = [];

  // E. Inventory
  late TextEditingController _quantityController;
  late TextEditingController _minStockController;
  late TextEditingController _maxStockController;

  // F. Pricing
  late TextEditingController _buyPriceController;
  late TextEditingController _sellPriceController;

  // G. Notes
  late TextEditingController _descController;

  bool _isLoadingMeta = true;
  bool _isSaving = false;

  static const List<String> _units = [
    'Pcs',
    'Box',
    'Pack',
    'Set',
    'Pair',
    'Meter',
  ];

  static const List<String> _accessoryBrandSuggestions = [
    'Anker',
    'Baseus',
    'UGREEN',
    'Audionic',
    'Ronin',
    'Joyroom',
    'Remax',
    'Oraimo',
    'Logitech',
    'Apple',
    'Samsung',
    'Dell',
    'HP',
    'Lenovo',
    'Kingston',
    'SanDisk',
    'Spigen',
    'Generic',
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    final specs = p?.specifications ?? const ProductSpecifications();

    _nameController = TextEditingController(text: p?.name ?? '');
    _brandController = TextEditingController(text: p?.brand ?? '');
    _selectedCategory = (p?.category?.trim().isNotEmpty ?? false)
        ? p!.category!.trim()
        : null;
    _selectedUnit = _units.contains(p?.unit) ? p!.unit : 'Pcs';
    _imagePath = p?.imagePath;
    _deviceType = p?.deviceType ?? 'universal';

    _connectorCtrl = TextEditingController(text: specs.connectorType ?? '');
    _wattageCtrl = TextEditingController(text: specs.wattage ?? '');
    _cableLengthCtrl = TextEditingController(text: specs.cableLength ?? '');
    _colorCtrl = TextEditingController(text: specs.color ?? '');
    _capacityCtrl = TextEditingController(text: specs.capacity ?? '');
    _materialCtrl = TextEditingController(text: specs.material ?? '');
    _warrantyCtrl = TextEditingController(text: specs.warrantyPeriod ?? '');

    _skuController = TextEditingController(text: p?.sku ?? '');
    _barcodeController = TextEditingController(text: p?.barcode ?? '');

    _quantityController = TextEditingController(
      text: p != null ? p.currentQuantity.toString() : '0',
    );
    _minStockController = TextEditingController(
      text: p != null ? p.minStockLevel.toString() : '5',
    );
    _maxStockController = TextEditingController(
      text: p != null ? p.maxStockLevel.toString() : '100',
    );

    _buyPriceController = TextEditingController(
      text: p != null ? p.buyingPrice.toStringAsFixed(0) : '',
    );
    _sellPriceController = TextEditingController(
      text: p != null ? p.sellingPrice.toStringAsFixed(0) : '',
    );
    _descController = TextEditingController(text: p?.description ?? '');

    _loadMetadata();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _brandController.dispose();
    _connectorCtrl.dispose();
    _wattageCtrl.dispose();
    _cableLengthCtrl.dispose();
    _colorCtrl.dispose();
    _capacityCtrl.dispose();
    _materialCtrl.dispose();
    _warrantyCtrl.dispose();
    _skuController.dispose();
    _barcodeController.dispose();
    _quantityController.dispose();
    _minStockController.dispose();
    _maxStockController.dispose();
    _buyPriceController.dispose();
    _sellPriceController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _loadMetadata() async {
    try {
      final results = await Future.wait<dynamic>([
        _compatRepo.getCategories(),
        _compatRepo.getDeviceBrands(),
        _compatRepo.getDeviceModels(),
        if (widget.product?.id != null)
          _compatRepo.getModelsForProduct(widget.product!.id!)
        else
          Future.value(const <DeviceModel>[]),
        if (widget.product?.id != null)
          _compatRepo.getVariantsForProduct(widget.product!.id!)
        else
          Future.value(const <SellableProductVariant>[]),
      ]);

      if (!mounted) return;
      final cats = results[0] as List<AccessoryCategory>;
      final brands = results[1] as List<DeviceBrand>;
      final models = results[2] as List<DeviceModel>;
      final existingModels = results[3] as List<DeviceModel>;
      final existingVariants = results[4] as List<SellableProductVariant>;

      setState(() {
        _categories = cats;
        _allDeviceBrands = brands;
        _allDeviceModels = models;
        for (final m in existingModels) {
          if (m.id != null) {
            _selectedModelIds.add(m.id!);
            _selectedBrandFilterIds.add(m.brandId);
          }
        }
        _sellableVariants = List.from(existingVariants);
        _isLoadingMeta = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingMeta = false);
    }
  }

  void _generateSku() {
    final clean = _nameController.text.trim().replaceAll(
      RegExp(r'[^A-Za-z0-9]'),
      '',
    );
    final prefix = clean.isNotEmpty
        ? clean.substring(0, clean.length >= 3 ? 3 : clean.length).toUpperCase()
        : 'ACC';
    final randomPart = DateTime.now().millisecondsSinceEpoch
        .toString()
        .substring(7);
    setState(() {
      _skuController.text = '$prefix-$randomPart';
    });
  }

  void _generateBarcode() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    setState(() {
      _barcodeController.text = timestamp.substring(timestamp.length - 12);
    });
  }

  Future<void> _pickImage() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'png', 'jpeg', 'webp'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        setState(() => _imagePath = files.first.path);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pick image: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _quickAddCategoryDialog() async {
    final nameCtrl = TextEditingController();
    String group = _deviceType == 'laptop' ? 'laptop' : 'mobile';

    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text(
            'Add Accessory Category',
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Category Name *',
                  hintText: 'e.g. MagSafe Rings, Laptop Sleeves',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: group,
                decoration: const InputDecoration(labelText: 'Category Group'),
                items: const [
                  DropdownMenuItem(
                    value: 'mobile',
                    child: Text('Mobile Accessories'),
                  ),
                  DropdownMenuItem(
                    value: 'laptop',
                    child: Text('Laptop Accessories'),
                  ),
                  DropdownMenuItem(
                    value: 'other',
                    child: Text('General Accessories'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => group = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final trimmed = nameCtrl.text.trim();
                if (trimmed.isEmpty) return;
                await _compatRepo.addCategory(trimmed, group);
                if (ctx.mounted) Navigator.pop(ctx, trimmed);
              },
              child: const Text('Save Category'),
            ),
          ],
        ),
      ),
    );

    if (created != null && mounted) {
      final refreshed = await _compatRepo.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = refreshed;
        _selectedCategory = created;
      });
    }
  }

  Future<void> _quickAddDeviceBrandDialog() async {
    final nameCtrl = TextEditingController();
    final targetType = _deviceType == 'laptop' ? 'laptop' : 'mobile';

    final added = await showDialog<DeviceBrand>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: const Text(
          'Add Compatible Device Brand',
          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: nameCtrl,
          decoration: InputDecoration(
            labelText: 'Device Brand Name *',
            hintText: targetType == 'laptop'
                ? 'e.g. MSI, Huawei, Surface'
                : 'e.g. Honor, Motorola, Sony',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final trimmed = nameCtrl.text.trim();
              if (trimmed.isEmpty) return;
              final brand = await _compatRepo.addOrGetDeviceBrand(
                trimmed,
                targetType,
              );
              if (ctx.mounted) Navigator.pop(ctx, brand);
            },
            child: const Text('Add Brand'),
          ),
        ],
      ),
    );

    if (added != null && mounted) {
      final brands = await _compatRepo.getDeviceBrands();
      if (!mounted) return;
      setState(() {
        _allDeviceBrands = brands;
        if (added.id != null) _selectedBrandFilterIds.add(added.id!);
      });
    }
  }

  Future<void> _quickAddDeviceModelDialog() async {
    final targetType = _deviceType == 'laptop' ? 'laptop' : 'mobile';
    final eligibleBrands = _allDeviceBrands
        .where((b) => b.deviceType == targetType || b.deviceType == 'both')
        .toList();
    if (eligibleBrands.isEmpty) return;

    int selectedBrandId =
        _selectedBrandFilterIds.isNotEmpty &&
            eligibleBrands.any((b) => b.id == _selectedBrandFilterIds.first)
        ? _selectedBrandFilterIds.first
        : eligibleBrands.first.id!;
    final modelCtrl = TextEditingController();

    final added = await showDialog<DeviceModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: Text(
            'Add Compatible ${targetType == 'laptop' ? 'Laptop' : 'Mobile'} Model',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: selectedBrandId,
                decoration: const InputDecoration(labelText: 'Device Brand'),
                items: eligibleBrands
                    .map(
                      (b) => DropdownMenuItem<int>(
                        value: b.id,
                        child: Text(b.name),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedBrandId = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: modelCtrl,
                decoration: InputDecoration(
                  labelText: 'Model Name *',
                  hintText: targetType == 'laptop'
                      ? 'e.g. MacBook Air M4 13", Latitude 5440'
                      : 'e.g. iPhone 16 Pro, Galaxy A56',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final trimmed = modelCtrl.text.trim();
                if (trimmed.isEmpty) return;
                final brandObj = eligibleBrands.firstWhere(
                  (b) => b.id == selectedBrandId,
                );
                final model = await _compatRepo.addOrGetDeviceModel(
                  brandId: selectedBrandId,
                  brandName: brandObj.name,
                  modelName: trimmed,
                  deviceType: targetType,
                );
                if (ctx.mounted) Navigator.pop(ctx, model);
              },
              child: const Text('Add Model'),
            ),
          ],
        ),
      ),
    );

    if (added != null && mounted) {
      final models = await _compatRepo.getDeviceModels();
      if (!mounted) return;
      setState(() {
        _allDeviceModels = models;
        if (added.id != null) {
          _selectedModelIds.add(added.id!);
          _selectedBrandFilterIds.add(added.brandId);
        }
      });
    }
  }

  Future<void> _openAddVariantDialog({
    SellableProductVariant? existing,
    int? editIndex,
  }) async {
    final labelCtrl = TextEditingController(text: existing?.variantLabel ?? '');
    final colorCtrl = TextEditingController(text: existing?.color ?? '');
    final connCtrl = TextEditingController(text: existing?.connectorType ?? '');
    final lenCtrl = TextEditingController(text: existing?.cableLength ?? '');
    final wattCtrl = TextEditingController(text: existing?.wattage ?? '');
    final otherCtrl = TextEditingController(text: existing?.otherOption ?? '');
    final skuCtrl = TextEditingController(text: existing?.sku ?? '');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final qtyCtrl = TextEditingController(
      text: existing != null ? existing.stockQuantity.toString() : '0',
    );
    final priceAdjCtrl = TextEditingController(
      text: existing != null && existing.priceAdjustment != 0
          ? existing.priceAdjustment.toStringAsFixed(0)
          : '',
    );

    final result = await showDialog<SellableProductVariant>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Text(
          existing == null ? 'Add Sellable Variant' : 'Edit Sellable Variant',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Variant Name *',
                    hintText: 'e.g. Black / USB-C / 2m',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: colorCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Color (Optional)',
                          hintText: 'e.g. Black',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: connCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Connector (Optional)',
                          hintText: 'e.g. USB-C',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: lenCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Cable Length',
                          hintText: 'e.g. 2m',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: wattCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Wattage',
                          hintText: 'e.g. 65W',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: otherCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Other Category Option (Optional)',
                    hintText: 'e.g. Matte Finish, 15.6 inch',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: skuCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Variant SKU',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: barcodeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Variant Barcode',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Variant Stock Qty',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: priceAdjCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Price Adj (+/- Rs)',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final autoLabel = [
                colorCtrl.text.trim(),
                connCtrl.text.trim(),
                lenCtrl.text.trim(),
                wattCtrl.text.trim(),
                otherCtrl.text.trim(),
              ].where((s) => s.isNotEmpty).join(' / ');
              final finalLabel = labelCtrl.text.trim().isNotEmpty
                  ? labelCtrl.text.trim()
                  : autoLabel;
              if (finalLabel.isEmpty) return;

              Navigator.pop(
                ctx,
                SellableProductVariant(
                  id: existing?.id,
                  productId: widget.product?.id,
                  variantLabel: finalLabel,
                  color: colorCtrl.text.trim().isNotEmpty
                      ? colorCtrl.text.trim()
                      : null,
                  connectorType: connCtrl.text.trim().isNotEmpty
                      ? connCtrl.text.trim()
                      : null,
                  cableLength: lenCtrl.text.trim().isNotEmpty
                      ? lenCtrl.text.trim()
                      : null,
                  wattage: wattCtrl.text.trim().isNotEmpty
                      ? wattCtrl.text.trim()
                      : null,
                  otherOption: otherCtrl.text.trim().isNotEmpty
                      ? otherCtrl.text.trim()
                      : null,
                  sku: skuCtrl.text.trim().isNotEmpty
                      ? skuCtrl.text.trim()
                      : null,
                  barcode: barcodeCtrl.text.trim().isNotEmpty
                      ? barcodeCtrl.text.trim()
                      : null,
                  stockQuantity: int.tryParse(qtyCtrl.text.trim()) ?? 0,
                  priceAdjustment:
                      double.tryParse(priceAdjCtrl.text.trim()) ?? 0.0,
                ),
              );
            },
            child: Text(existing == null ? 'Add Variant' : 'Update Variant'),
          ),
        ],
      ),
    );

    if (result != null && mounted) {
      setState(() {
        if (editIndex != null) {
          _sellableVariants[editIndex] = result;
        } else {
          _sellableVariants.add(result);
        }
        final totalVariantStock = _sellableVariants.fold<int>(
          0,
          (sum, v) => sum + v.stockQuantity,
        );
        if (totalVariantStock > 0) {
          _quantityController.text = totalVariantStock.toString();
        }
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final buyPrice = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
      final sellPrice =
          double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
      final quantity = int.tryParse(_quantityController.text.trim()) ?? 0;
      final minStock = int.tryParse(_minStockController.text.trim()) ?? 5;
      final maxStock = int.tryParse(_maxStockController.text.trim()) ?? 100;

      final specs = ProductSpecifications(
        connectorType: _connectorCtrl.text.trim().isNotEmpty
            ? _connectorCtrl.text.trim()
            : null,
        wattage: _wattageCtrl.text.trim().isNotEmpty
            ? _wattageCtrl.text.trim()
            : null,
        cableLength: _cableLengthCtrl.text.trim().isNotEmpty
            ? _cableLengthCtrl.text.trim()
            : null,
        color: _colorCtrl.text.trim().isNotEmpty
            ? _colorCtrl.text.trim()
            : null,
        capacity: _capacityCtrl.text.trim().isNotEmpty
            ? _capacityCtrl.text.trim()
            : null,
        material: _materialCtrl.text.trim().isNotEmpty
            ? _materialCtrl.text.trim()
            : null,
        warrantyPeriod: _warrantyCtrl.text.trim().isNotEmpty
            ? _warrantyCtrl.text.trim()
            : null,
      );

      final updatedProduct = Product(
        id: widget.product?.id,
        name: _nameController.text.trim(),
        sku: _skuController.text.trim().isNotEmpty
            ? _skuController.text.trim()
            : null,
        barcode: _barcodeController.text.trim().isNotEmpty
            ? _barcodeController.text.trim()
            : null,
        category: _selectedCategory,
        brand: _brandController.text.trim().isNotEmpty
            ? _brandController.text.trim()
            : null,
        unit: _selectedUnit,
        currentQuantity: quantity,
        minStockLevel: minStock,
        maxStockLevel: maxStock,
        buyingPrice: buyPrice,
        sellingPrice: sellPrice,
        imagePath: _imagePath,
        deviceType: _deviceType,
        specificationsJson: specs.toJsonString(),
        description: _descController.text.trim().isNotEmpty
            ? _descController.text.trim()
            : null,
        createdAt: widget.product?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Keep legacy variants_json populated with sellable variant labels for
      // backward compatibility with existing POS / Invoice views.
      updatedProduct.variants = _sellableVariants
          .map(
            (v) => ProductVariant(
              name: 'Variant',
              value: v.displaySummary,
              priceAdjustment: v.priceAdjustment != 0
                  ? v.priceAdjustment
                  : null,
            ),
          )
          .toList();

      int productId;
      if (widget.product == null) {
        productId = await _productRepo.addProduct(updatedProduct);
      } else {
        await _productRepo.updateProduct(updatedProduct);
        productId = widget.product!.id!;
      }

      // Persist explicit compatibility mappings (never infer compatibility on Universal)
      final List<int> modelIdsToSave = _deviceType == 'universal'
          ? const []
          : _selectedModelIds.toList();
      await _compatRepo.setProductCompatibility(productId, modelIdsToSave);

      // Persist structured sellable variants
      await _compatRepo.saveProductVariants(productId, _sellableVariants);

      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.product == null
                  ? 'Accessory "${updatedProduct.name}" added to catalog'
                  : 'Accessory "${updatedProduct.name}" updated',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving accessory: $e'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.product != null;
    final buy = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
    final sell = double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
    final margin = sell - buy;
    final marginPct = buy > 0 ? (margin / buy) * 100.0 : 0.0;

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 820,
          maxHeight: MediaQuery.of(context).size.height * 0.92,
        ),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              decoration: const BoxDecoration(
                color: AppColors.secondary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(AppTheme.radiusLg),
                  topRight: Radius.circular(AppTheme.radiusLg),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isEditing ? Icons.edit_outlined : Icons.add_box_outlined,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEditing
                              ? 'Edit Accessory Product'
                              : 'Add New Mobile / Laptop Accessory',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'Configure basic info, device compatibility, specifications, variants, stock & pricing',
                          style: TextStyle(
                            color: AppColors.sidebarTextMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: _isLoadingMeta
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // A. BASIC INFORMATION
                            _buildSectionTitle('A. BASIC INFORMATION'),
                            const SizedBox(height: 12),
                            _buildBasicInfoSection(),

                            const SizedBox(height: 22),

                            // B. COMPATIBILITY
                            _buildSectionTitle('B. COMPATIBILITY'),
                            const SizedBox(height: 12),
                            _buildCompatibilitySection(),

                            const SizedBox(height: 22),

                            // C. SPECIFICATIONS
                            _buildSectionTitle(
                              'C. SPECIFICATIONS (OPTIONAL)',
                              trailing: TextButton(
                                onPressed: () => setState(
                                  () =>
                                      _showAllSpecFields = !_showAllSpecFields,
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: const Size(0, 26),
                                ),
                                child: Text(
                                  _showAllSpecFields
                                      ? 'Show Relevant Only'
                                      : 'Show All Spec Fields',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            _buildSpecificationsSection(),

                            const SizedBox(height: 22),

                            // D. IDENTIFICATION & VARIANTS
                            _buildSectionTitle('D. IDENTIFICATION & VARIANTS'),
                            const SizedBox(height: 12),
                            _buildIdentificationAndVariantsSection(),

                            const SizedBox(height: 22),

                            // E. INVENTORY
                            _buildSectionTitle('E. INVENTORY'),
                            const SizedBox(height: 12),
                            _buildInventorySection(),

                            const SizedBox(height: 22),

                            // F. PRICING
                            _buildSectionTitle('F. PRICING & MARGIN'),
                            const SizedBox(height: 12),
                            _buildPricingSection(margin, marginPct),

                            const SizedBox(height: 22),

                            // G. NOTES
                            _buildSectionTitle('G. NOTES'),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: _descController,
                              maxLines: 3,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                              decoration: const InputDecoration(
                                hintText:
                                    'Optional shelf location, supplier warranty notes, or packaging details...',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),

            const Divider(height: 1, color: AppColors.cardBorder),

            // Footer
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _isSaving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 17),
                    label: Text(isEditing ? 'Save Changes' : 'Save Accessory'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, {Widget? trailing}) {
    return Row(
      children: [
        Container(
          width: 3,
          height: 14,
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: AppColors.textSecondary,
            letterSpacing: 0.7,
          ),
        ),
        const Spacer(),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildBasicInfoSection() {
    final categoryNames = <String>{
      ..._categories.map((c) => c.name),
      if (_selectedCategory != null && _selectedCategory!.isNotEmpty)
        _selectedCategory!,
    }.toList();

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Product Image Picker
            Column(
              children: [
                GestureDetector(
                  onTap: _pickImage,
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _imagePath != null && File(_imagePath!).existsSync()
                        ? Image.file(File(_imagePath!), fit: BoxFit.cover)
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 24,
                                color: AppColors.primary,
                              ),
                              SizedBox(height: 3),
                              Text(
                                'Image',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (_imagePath != null)
                  TextButton(
                    onPressed: () => setState(() => _imagePath = null),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text('Remove', style: TextStyle(fontSize: 11)),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  TextFormField(
                    controller: _nameController,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Product Name *',
                      hintText:
                          'e.g. Anker 65W GaN Charger / Silicone MagSafe Cover',
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Enter product name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      // Category Selector + Quick Add
                      Expanded(
                        flex: 6,
                        child: Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('cat_$_selectedCategory'),
                                initialValue: _selectedCategory,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Category *',
                                ),
                                items: categoryNames.map((name) {
                                  final match = _categories
                                      .where((c) => c.name == name)
                                      .toList();
                                  final tag = match.isNotEmpty
                                      ? (match.first.groupType == 'laptop'
                                            ? 'Laptop'
                                            : 'Mobile')
                                      : null;
                                  return DropdownMenuItem<String>(
                                    value: name,
                                    child: Text(
                                      tag != null ? '$name ($tag)' : name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  setState(() {
                                    _selectedCategory = val;
                                    // Smart default device type from category group
                                    final match = _categories
                                        .where((c) => c.name == val)
                                        .toList();
                                    if (widget.product == null &&
                                        match.isNotEmpty) {
                                      final lower = (val ?? '').toLowerCase();
                                      if (lower.contains('cover') ||
                                          lower.contains('screen protector')) {
                                        _deviceType = 'mobile';
                                      } else if (lower.contains(
                                            'laptop charger',
                                          ) ||
                                          lower.contains('laptop batter')) {
                                        _deviceType = 'laptop';
                                      }
                                    }
                                  });
                                },
                                validator: (v) => v == null || v.trim().isEmpty
                                    ? 'Select a category'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: 'Add new category',
                              child: IconButton(
                                icon: const Icon(
                                  Icons.add_circle_outline_rounded,
                                  color: AppColors.primary,
                                ),
                                onPressed: _quickAddCategoryDialog,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Unit
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedUnit,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: _units
                              .map(
                                (u) =>
                                    DropdownMenuItem(value: u, child: Text(u)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _selectedUnit = v);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Accessory Brand field with quick suggestions
        Autocomplete<String>(
          initialValue: TextEditingValue(text: _brandController.text),
          optionsBuilder: (textEditingValue) {
            final q = textEditingValue.text.trim().toLowerCase();
            if (q.isEmpty) return _accessoryBrandSuggestions;
            return _accessoryBrandSuggestions.where(
              (b) => b.toLowerCase().contains(q),
            );
          },
          onSelected: (selection) => _brandController.text = selection,
          fieldViewBuilder: (ctx, ctrl, focusNode, onSubmit) {
            ctrl.addListener(() {
              _brandController.text = ctrl.text;
            });
            return TextFormField(
              controller: ctrl,
              focusNode: focusNode,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textPrimary,
              ),
              decoration: const InputDecoration(
                labelText: 'Accessory Brand',
                hintText: 'e.g. Anker, Baseus, UGREEN, Audionic, Logitech',
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCompatibilitySection() {
    final bool isUniversal = _deviceType == 'universal';
    final eligibleBrands = _allDeviceBrands
        .where((b) => b.deviceType == _deviceType || b.deviceType == 'both')
        .toList();

    final eligibleModels = _allDeviceModels.where((m) {
      if (m.deviceType != _deviceType) return false;
      if (_selectedBrandFilterIds.isNotEmpty &&
          !_selectedBrandFilterIds.contains(m.brandId)) {
        return false;
      }
      if (_modelSearchQuery.trim().isNotEmpty) {
        final q = _modelSearchQuery.trim().toLowerCase();
        return m.name.toLowerCase().contains(q) ||
            m.brandName.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final selectedModelObjects = _allDeviceModels
        .where((m) => m.id != null && _selectedModelIds.contains(m.id!))
        .toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Device Type Selector
          Row(
            children: [
              const Text(
                'Device Type:',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              _deviceTypePill('Mobile', 'mobile', Icons.smartphone_outlined),
              const SizedBox(width: 8),
              _deviceTypePill('Laptop', 'laptop', Icons.laptop_mac_outlined),
              const SizedBox(width: 8),
              _deviceTypePill(
                'Universal',
                'universal',
                Icons.all_inclusive_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (isUniversal)
            const Text(
              'Universal / specification-based accessory (e.g. USB cables, keyboards, power banks, hubs). Specific device models are optional and not required.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            )
          else ...[
            // Compatible Device Brands filter chips
            Row(
              children: [
                const Text(
                  'Compatible Device Brands',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _quickAddDeviceBrandDialog,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text(
                    'Add Brand',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: eligibleBrands.map((b) {
                final selected =
                    b.id != null && _selectedBrandFilterIds.contains(b.id!);
                return FilterChip(
                  label: Text(b.name, style: const TextStyle(fontSize: 11.5)),
                  selected: selected,
                  selectedColor: AppColors.primaryLight,
                  checkmarkColor: AppColors.primaryDark,
                  side: BorderSide(
                    color: selected ? AppColors.primary : AppColors.cardBorder,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (val) {
                    if (b.id == null) return;
                    setState(() {
                      if (val) {
                        _selectedBrandFilterIds.add(b.id!);
                      } else {
                        _selectedBrandFilterIds.remove(b.id!);
                      }
                    });
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 12),

            // Compatible Models Multi-Select
            Row(
              children: [
                const Text(
                  'Compatible Models (Select one or multiple)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _quickAddDeviceModelDialog,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text(
                    'Add Model',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: TextField(
                onChanged: (v) => setState(() => _modelSearchQuery = v),
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(
                  hintText: 'Filter compatible models...',
                  prefixIcon: Icon(Icons.search_rounded, size: 16),
                  contentPadding: EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 130),
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: eligibleModels.isEmpty
                  ? const Center(
                      child: Text(
                        'No matching models. Click "+ Add Model" to register a device model.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: eligibleModels.map((m) {
                          final isSelected =
                              m.id != null && _selectedModelIds.contains(m.id!);
                          return FilterChip(
                            label: Text(
                              m.fullLabel,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: isSelected,
                            selectedColor: AppColors.secondary,
                            labelStyle: TextStyle(
                              color: isSelected
                                  ? Colors.white
                                  : AppColors.textPrimary,
                            ),
                            checkmarkColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                            onSelected: (val) {
                              if (m.id == null) return;
                              setState(() {
                                if (val) {
                                  _selectedModelIds.add(m.id!);
                                } else {
                                  _selectedModelIds.remove(m.id!);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
            ),

            if (selectedModelObjects.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Selected (${selectedModelObjects.length}): ${selectedModelObjects.map((m) => m.fullLabel).join(', ')}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _deviceTypePill(String label, String value, IconData icon) {
    final active = _deviceType == value;
    return InkWell(
      onTap: () {
        setState(() {
          _deviceType = value;
          _selectedBrandFilterIds.clear();
          // Keep only model IDs matching new device type
          final validIds = _allDeviceModels
              .where((m) => m.deviceType == value && m.id != null)
              .map((m) => m.id!)
              .toSet();
          _selectedModelIds.removeWhere((id) => !validIds.contains(id));
        });
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: active ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? AppColors.accent : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? Colors.white : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpecificationsSection() {
    final relevant = ProductSpecifications.relevantKeysForCategory(
      _selectedCategory,
    );

    bool showKey(String key, TextEditingController ctrl) =>
        _showAllSpecFields ||
        relevant.contains(key) ||
        ctrl.text.trim().isNotEmpty;

    final fields = <Widget>[
      if (showKey('connector_type', _connectorCtrl))
        _specField(
          _connectorCtrl,
          'Connector Type',
          'e.g. USB-C, Lightning, HDMI, 3.5mm',
        ),
      if (showKey('wattage', _wattageCtrl))
        _specField(_wattageCtrl, 'Wattage', 'e.g. 20W, 33W, 65W, 100W'),
      if (showKey('cable_length', _cableLengthCtrl))
        _specField(_cableLengthCtrl, 'Cable Length', 'e.g. 1m, 1.5m, 2m'),
      if (showKey('color', _colorCtrl))
        _specField(_colorCtrl, 'Color', 'e.g. Black, White, Transparent'),
      if (showKey('capacity', _capacityCtrl))
        _specField(_capacityCtrl, 'Capacity', 'e.g. 20,000mAh, 512GB'),
      if (showKey('material', _materialCtrl))
        _specField(
          _materialCtrl,
          'Material',
          'e.g. Silicone, Tempered Glass, Braided Nylon',
        ),
      if (showKey('warranty_period', _warrantyCtrl))
        _specField(
          _warrantyCtrl,
          'Warranty Period',
          'e.g. 7 Days Check, 6 Months, 1 Year',
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final double itemWidth = constraints.maxWidth >= 560
            ? (constraints.maxWidth - 20) / 3
            : (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: fields
              .map((f) => SizedBox(width: itemWidth, child: f))
              .toList(),
        );
      },
    );
  }

  Widget _specField(
    TextEditingController controller,
    String label,
    String hint,
  ) {
    return TextFormField(
      controller: controller,
      style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  Widget _buildIdentificationAndVariantsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _skuController,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: 'SKU',
                  hintText: 'e.g. ANK-65W-01',
                  suffixIcon: IconButton(
                    icon: const Icon(
                      Icons.autorenew_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Auto-generate SKU',
                    onPressed: _generateSku,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _barcodeController,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration(
                  labelText: 'Barcode',
                  hintText: 'Scan or generate barcode',
                  suffixIcon: IconButton(
                    icon: const Icon(
                      Icons.qr_code_2_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    tooltip: 'Auto-generate Barcode',
                    onPressed: _generateBarcode,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: AppTheme.subtlePanelDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sellable Variants (Optional)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'Add variants (Color, Connector, Cable Length, Wattage) with individual SKU, barcode & stock qty',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openAddVariantDialog(),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text('Add Variant'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 32),
                    ),
                  ),
                ],
              ),
              if (_sellableVariants.isNotEmpty) ...[
                const SizedBox(height: 10),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _sellableVariants.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: AppColors.cardBorder),
                  itemBuilder: (context, idx) {
                    final v = _sellableVariants[idx];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  v.displaySummary,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                Text(
                                  [
                                    if (v.sku != null) 'SKU: ${v.sku}',
                                    if (v.barcode != null)
                                      'Barcode: ${v.barcode}',
                                    'Stock: ${v.stockQuantity}',
                                    if (v.priceAdjustment != 0)
                                      'Price Adj: ${v.priceAdjustment > 0 ? '+' : ''}Rs ${v.priceAdjustment.toStringAsFixed(0)}',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                            onPressed: () => _openAddVariantDialog(
                              existing: v,
                              editIndex: idx,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: AppColors.danger,
                            ),
                            onPressed: () {
                              setState(() => _sellableVariants.removeAt(idx));
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInventorySection() {
    return Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: _quantityController,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: 'Current Quantity *'),
            validator: (v) => v == null || int.tryParse(v.trim()) == null
                ? 'Enter qty'
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: _minStockController,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: 'Minimum Stock *'),
            validator: (v) => v == null || int.tryParse(v.trim()) == null
                ? 'Enter min stock'
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: _maxStockController,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 13.5),
            decoration: const InputDecoration(
              labelText: 'Maximum Stock (Optional)',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPricingSection(double margin, double marginPct) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: _buyPriceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(
              labelText: 'Purchase Price (Rs) *',
              prefixText: 'Rs ',
            ),
            validator: (v) => v == null || double.tryParse(v.trim()) == null
                ? 'Enter purchase price'
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: _sellPriceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(
              labelText: 'Selling Price (Rs) *',
              prefixText: 'Rs ',
            ),
            validator: (v) => v == null || double.tryParse(v.trim()) == null
                ? 'Enter selling price'
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: margin >= 0
                  ? AppColors.successLight
                  : AppColors.dangerLight,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(
                color: (margin >= 0 ? AppColors.success : AppColors.danger)
                    .withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Estimated Margin',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  '${margin >= 0 ? '+' : ''}Rs ${margin.toStringAsFixed(0)} (${marginPct.toStringAsFixed(1)}%)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: margin >= 0 ? AppColors.success : AppColors.danger,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
