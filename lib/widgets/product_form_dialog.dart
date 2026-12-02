import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/product_repository.dart';
import '../models/compatibility_models.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../utils/constants.dart';

/// Streamlined, commercial desktop Add / Edit Accessory dialog for a
/// Mobile & Laptop Accessories Shop.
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

  static final List<TextInputFormatter> _intFormatters = [
    FilteringTextInputFormatter.digitsOnly,
  ];
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  // 1. Product Information
  late TextEditingController _nameController;
  late TextEditingController _brandController;
  String? _selectedCategory;
  String _selectedUnit = 'Pcs';
  String? _imagePath;

  // 2. Device Compatibility
  String _deviceType = 'mobile'; // 'mobile', 'laptop', 'universal'
  bool _userPickedDeviceType = false;
  List<AccessoryCategory> _categories = [];
  List<DeviceBrand> _allDeviceBrands = [];
  List<DeviceModel> _allDeviceModels = [];
  int? _activeDeviceBrandId;
  final Set<int> _selectedModelIds = {};
  final TextEditingController _modelSearchController = TextEditingController();

  // 3. Category-Relevant Optional Specifications
  late TextEditingController _connectorCtrl;
  late TextEditingController _wattageCtrl;
  late TextEditingController _cableLengthCtrl;
  late TextEditingController _colorCtrl;
  late TextEditingController _capacityCtrl;
  late TextEditingController _materialCtrl;
  late TextEditingController _outputCtrl;
  late TextEditingController _connectionTypeCtrl;
  late TextEditingController _protectorTypeCtrl;
  late TextEditingController _laptopSizeCtrl;
  late TextEditingController _interfaceTypeCtrl;
  late TextEditingController _accessoryTypeCtrl;
  String? _preservedWarranty; // Preserved silently on edit

  // 4. Identification & Optional Variants
  late TextEditingController _skuController;
  late TextEditingController _barcodeController;
  List<SellableProductVariant> _sellableVariants = [];
  bool _showVariantsSection = false;

  // 5. Stock & Pricing
  late TextEditingController _quantityController;
  late TextEditingController _minStockController;
  late TextEditingController _buyPriceController;
  late TextEditingController _sellPriceController;

  // 6. Optional Additional Details (Notes — collapsed by default)
  late TextEditingController _descController;
  bool _showAdditionalDetails = false;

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

    if (p != null) {
      _deviceType = p.deviceType;
      _userPickedDeviceType = true;
    } else {
      _deviceType = 'mobile';
    }

    _connectorCtrl = TextEditingController(text: specs.connectorType ?? '');
    _wattageCtrl = TextEditingController(text: specs.wattage ?? '');
    _cableLengthCtrl = TextEditingController(text: specs.cableLength ?? '');
    _colorCtrl = TextEditingController(text: specs.color ?? '');
    _capacityCtrl = TextEditingController(text: specs.capacity ?? '');
    _materialCtrl = TextEditingController(text: specs.material ?? '');
    _outputCtrl = TextEditingController(text: specs.output ?? '');
    _connectionTypeCtrl =
        TextEditingController(text: specs.connectionType ?? '');
    _protectorTypeCtrl =
        TextEditingController(text: specs.protectorType ?? '');
    _laptopSizeCtrl = TextEditingController(text: specs.laptopSize ?? '');
    _interfaceTypeCtrl =
        TextEditingController(text: specs.interfaceType ?? '');
    _accessoryTypeCtrl =
        TextEditingController(text: specs.accessoryType ?? '');
    _preservedWarranty = specs.warrantyPeriod;

    _skuController = TextEditingController(text: p?.sku ?? '');
    _barcodeController = TextEditingController(text: p?.barcode ?? '');

    _quantityController = TextEditingController(
      text: p != null ? p.currentQuantity.toString() : '0',
    );
    _minStockController = TextEditingController(
      text: p != null ? p.minStockLevel.toString() : '5',
    );
    _buyPriceController = TextEditingController(
      text: p != null ? _formatCleanPrice(p.buyingPrice) : '',
    );
    _sellPriceController = TextEditingController(
      text: p != null ? _formatCleanPrice(p.sellingPrice) : '',
    );
    _descController = TextEditingController(text: p?.description ?? '');
    _showAdditionalDetails =
        p?.description != null && p!.description!.trim().isNotEmpty;

    _loadMetadata();
  }

  String _formatCleanPrice(double price) {
    if (price == price.roundToDouble()) return price.toStringAsFixed(0);
    return price.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _brandController.dispose();
    _modelSearchController.dispose();
    _connectorCtrl.dispose();
    _wattageCtrl.dispose();
    _cableLengthCtrl.dispose();
    _colorCtrl.dispose();
    _capacityCtrl.dispose();
    _materialCtrl.dispose();
    _outputCtrl.dispose();
    _connectionTypeCtrl.dispose();
    _protectorTypeCtrl.dispose();
    _laptopSizeCtrl.dispose();
    _interfaceTypeCtrl.dispose();
    _accessoryTypeCtrl.dispose();
    _skuController.dispose();
    _barcodeController.dispose();
    _quantityController.dispose();
    _minStockController.dispose();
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
          }
        }
        if (existingModels.isNotEmpty) {
          _activeDeviceBrandId = existingModels.first.brandId;
        }
        _sellableVariants = List.from(existingVariants);
        _showVariantsSection = _sellableVariants.isNotEmpty;
        _isLoadingMeta = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoadingMeta = false);
    }
  }

  void _onCategoryChanged(String? newCategory) {
    setState(() {
      _selectedCategory = newCategory;
      if (!_userPickedDeviceType && newCategory != null) {
        final match = _categories.where((c) => c.name == newCategory);
        if (match.isNotEmpty) {
          final group = match.first.groupType;
          if (group == 'mobile' || group == 'laptop') {
            _deviceType = group;
            _activeDeviceBrandId = null;
          } else {
            _deviceType = 'universal';
          }
        }
      }
    });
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
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'png', 'jpeg', 'webp'],
      );
      if (result.isNotEmpty && result.first.path != null) {
        setState(() => _imagePath = result.first.path);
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
    String? errorText;

    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text(
            'Add Accessory Category',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Category Name *',
                    hintText: 'Enter category name',
                    errorText: errorText,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: group,
                  decoration: const InputDecoration(
                    labelText: 'Category Group',
                  ),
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                final trimmed = nameCtrl.text.trim();
                if (trimmed.isEmpty) {
                  setDialogState(() => errorText = 'Category name is required.');
                  return;
                }
                final res = await _compatRepo.addCategory(trimmed, group);
                if (!ctx.mounted) return;
                if (res == -1) {
                  setDialogState(
                    () => errorText = 'Category "$trimmed" already exists.',
                  );
                  return;
                }
                Navigator.pop(ctx, trimmed);
              },
              child: const Text('Add Category'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();

    if (created != null && mounted) {
      final refreshed = await _compatRepo.getCategories();
      if (!mounted) return;
      setState(() {
        _categories = refreshed;
      });
      _onCategoryChanged(created);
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
          'Add Device Brand',
          style: AppTheme.cardTitleStyle,
        ),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Device Brand Name *',
              hintText: targetType == 'laptop'
                  ? 'e.g. Dell, HP, Lenovo, MSI'
                  : 'e.g. Apple, Samsung, Xiaomi',
            ),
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
    nameCtrl.dispose();

    if (added != null && mounted) {
      final brands = await _compatRepo.getDeviceBrands();
      if (!mounted) return;
      setState(() {
        _allDeviceBrands = brands;
        _activeDeviceBrandId = added.id;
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
        (_activeDeviceBrandId != null &&
            eligibleBrands.any((b) => b.id == _activeDeviceBrandId))
        ? _activeDeviceBrandId!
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
            'Add ${targetType == 'laptop' ? 'Laptop' : 'Mobile'} Model',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 380,
            child: Column(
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
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Model Name *',
                    hintText: targetType == 'laptop'
                        ? 'e.g. MacBook Air M3, XPS 15'
                        : 'e.g. iPhone 16 Pro, Galaxy S24',
                  ),
                ),
              ],
            ),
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
    modelCtrl.dispose();

    if (added != null && mounted) {
      final models = await _compatRepo.getDeviceModels();
      if (!mounted) return;
      setState(() {
        _allDeviceModels = models;
        if (added.id != null) {
          _selectedModelIds.add(added.id!);
          _activeDeviceBrandId = added.brandId;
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
          ? _formatCleanPrice(existing.priceAdjustment)
          : '',
    );

    final result = await showDialog<SellableProductVariant>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: Text(
          existing == null ? 'Add Variant' : 'Edit Variant',
          style: AppTheme.cardTitleStyle,
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  autofocus: true,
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
                          labelText: 'Color',
                          hintText: 'e.g. Black',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: connCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Connector',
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
                    labelText: 'Other Option',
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
                        inputFormatters: _intFormatters,
                        decoration: const InputDecoration(
                          labelText: 'Stock Quantity',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: priceAdjCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Price Adj (+/- ${AppStrings.currency})',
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

    labelCtrl.dispose();
    colorCtrl.dispose();
    connCtrl.dispose();
    lenCtrl.dispose();
    wattCtrl.dispose();
    otherCtrl.dispose();
    skuCtrl.dispose();
    barcodeCtrl.dispose();
    qtyCtrl.dispose();
    priceAdjCtrl.dispose();

    if (result != null && mounted) {
      setState(() {
        _showVariantsSection = true;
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
      // Preserve existing maxStockLevel silently so no DB data is lost
      final maxStock = widget.product?.maxStockLevel ?? 100;

      String? cleanText(TextEditingController c) =>
          c.text.trim().isNotEmpty ? c.text.trim() : null;

      final specs = ProductSpecifications(
        connectorType: cleanText(_connectorCtrl),
        wattage: cleanText(_wattageCtrl),
        cableLength: cleanText(_cableLengthCtrl),
        color: cleanText(_colorCtrl),
        capacity: cleanText(_capacityCtrl),
        material: cleanText(_materialCtrl),
        output: cleanText(_outputCtrl),
        connectionType: cleanText(_connectionTypeCtrl),
        protectorType: cleanText(_protectorTypeCtrl),
        laptopSize: cleanText(_laptopSizeCtrl),
        interfaceType: cleanText(_interfaceTypeCtrl),
        accessoryType: cleanText(_accessoryTypeCtrl),
        warrantyPeriod: _preservedWarranty,
      );

      final updatedProduct = Product(
        id: widget.product?.id,
        name: _nameController.text.trim(),
        sku: cleanText(_skuController),
        barcode: cleanText(_barcodeController),
        category: _selectedCategory,
        brand: cleanText(_brandController),
        unit: _selectedUnit,
        currentQuantity: quantity,
        minStockLevel: minStock,
        maxStockLevel: maxStock,
        buyingPrice: buyPrice,
        sellingPrice: sellPrice,
        imagePath: _imagePath,
        deviceType: _deviceType,
        specificationsJson: specs.toJsonString(),
        description: cleanText(_descController),
        createdAt: widget.product?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Keep legacy variants_json synced for backward compatibility with POS / Invoices
      updatedProduct.variants = _sellableVariants
          .map(
            (v) => ProductVariant(
              name: 'Variant',
              value: v.displaySummary,
              priceAdjustment:
                  v.priceAdjustment != 0 ? v.priceAdjustment : null,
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

      // Persist explicit compatibility mappings matching the active device type
      // (always empty for Universal)
      final List<int> modelIdsToSave = _deviceType == 'universal'
          ? const []
          : _allDeviceModels
                .where(
                  (m) =>
                      m.id != null &&
                      m.deviceType == _deviceType &&
                      _selectedModelIds.contains(m.id),
                )
                .map((m) => m.id!)
                .toList();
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
                  ? 'Accessory "${updatedProduct.name}" added.'
                  : 'Accessory "${updatedProduct.name}" updated.',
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

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 740,
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          children: [
            // 1. Fixed Navy Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    ),
                    child: Icon(
                      isEditing
                          ? Icons.inventory_2_outlined
                          : Icons.add_box_outlined,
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
                          isEditing ? 'Edit Accessory' : 'Add New Accessory',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'Enter product details, compatibility, stock and pricing.',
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

            // Scrollable Form Body
            Expanded(
              child: _isLoadingMeta
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 2. Product Information
                            _buildSectionHeader(
                              Icons.inventory_2_outlined,
                              'Product Information',
                            ),
                            const SizedBox(height: 12),
                            _buildProductInfoSection(),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 3. Device Compatibility
                            _buildSectionHeader(
                              _deviceType == 'laptop'
                                  ? Icons.laptop_mac_outlined
                                  : Icons.smartphone_outlined,
                              'Device Compatibility',
                            ),
                            const SizedBox(height: 12),
                            _buildCompatibilitySection(),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 4. Category-Relevant Specifications (Optional)
                            _buildSectionHeader(
                              Icons.tune_rounded,
                              'Specifications (Optional)',
                            ),
                            const SizedBox(height: 10),
                            _buildSpecificationsSection(),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 5. Product Identification
                            _buildSectionHeader(
                              Icons.qr_code_2_rounded,
                              'Product Identification',
                            ),
                            const SizedBox(height: 12),
                            _buildIdentificationSection(),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 6. Product Variants (Collapsed by default)
                            _buildVariantsSection(),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 7. Stock & Pricing
                            _buildSectionHeader(
                              Icons.sell_outlined,
                              'Stock & Pricing',
                            ),
                            const SizedBox(height: 12),
                            _buildStockAndPricingSection(isEditing: isEditing),

                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 16),
                              child: Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                            ),

                            // 8. Additional Details (Collapsed optional notes)
                            _buildAdditionalDetailsSection(),
                          ],
                        ),
                      ),
                    ),
            ),

            // 10. Fixed Footer
            const Divider(height: 1, color: AppColors.cardBorder),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              color: AppColors.surface,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _isSaving ? null : () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                    ),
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
                    label: Text(_isSaving ? 'Saving...' : 'Save Accessory'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.secondary),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  InputDecoration _compactDecoration({
    required String label,
    String? hint,
    Widget? suffixIcon,
    String? prefixText,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixText: prefixText,
      isDense: true,
      labelStyle: const TextStyle(fontSize: 12),
      hintStyle: const TextStyle(fontSize: 12, color: AppColors.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      suffixIcon: suffixIcon,
    );
  }

  // ---------------------------------------------------------------------------
  // Section 2: Product Information (Compact layout + compact thumbnail upload)
  // ---------------------------------------------------------------------------

  Widget _buildProductInfoSection() {
    final categoryNames = <String>[
      ..._categories.map((c) => c.name),
      if (_selectedCategory != null &&
          !_categories.any((c) => c.name == _selectedCategory))
        _selectedCategory!,
    ];

    final hasImage = _imagePath != null && File(_imagePath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Compact Optional Image Picker
            Column(
              children: [
                InkWell(
                  onTap: _pickImage,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: hasImage
                        ? Image.file(File(_imagePath!), fit: BoxFit.cover)
                        : const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 20,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Image',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (hasImage) ...[
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => setState(() => _imagePath = null),
                    child: const Text(
                      'Remove',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                children: [
                  TextFormField(
                    controller: _nameController,
                    style: const TextStyle(fontSize: 13),
                    decoration: _compactDecoration(
                      label: 'Product Name *',
                      hint: 'e.g. Anker 30W USB-C Fast Charger',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Product name is required.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Category * + Quick Add
                      Expanded(
                        flex: 5,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('cat-$_selectedCategory'),
                                initialValue:
                                    categoryNames.contains(_selectedCategory)
                                    ? _selectedCategory
                                    : null,
                                isExpanded: true,
                                decoration: _compactDecoration(
                                  label: 'Category *',
                                  hint: 'Select category',
                                ),
                                items: categoryNames
                                    .map(
                                      (name) => DropdownMenuItem<String>(
                                        value: name,
                                        child: Text(
                                          name,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12.5),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _onCategoryChanged,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Category is required.'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: 'Add new category',
                              child: SizedBox(
                                height: 40,
                                width: 38,
                                child: OutlinedButton(
                                  onPressed: _quickAddCategoryDialog,
                                  style: OutlinedButton.styleFrom(
                                    padding: EdgeInsets.zero,
                                  ),
                                  child: const Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: AppColors.primaryDark,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Accessory Brand (Autocomplete)
                      Expanded(
                        flex: 4,
                        child: Autocomplete<String>(
                          initialValue: TextEditingValue(
                            text: _brandController.text,
                          ),
                          optionsBuilder: (textEditingValue) {
                            final q = textEditingValue.text
                                .trim()
                                .toLowerCase();
                            if (q.isEmpty) {
                              return _accessoryBrandSuggestions.take(6);
                            }
                            return _accessoryBrandSuggestions.where(
                              (b) => b.toLowerCase().contains(q),
                            );
                          },
                          onSelected: (val) => _brandController.text = val,
                          fieldViewBuilder:
                              (context, ctrl, focusNode, onSubmit) {
                                if (ctrl.text != _brandController.text) {
                                  ctrl.text = _brandController.text;
                                }
                                return TextFormField(
                                  controller: ctrl,
                                  focusNode: focusNode,
                                  style: const TextStyle(fontSize: 13),
                                  onChanged: (v) => _brandController.text = v,
                                  decoration: _compactDecoration(
                                    label: 'Accessory Brand',
                                    hint: 'e.g. Anker, Baseus, Logitech',
                                  ),
                                );
                              },
                        ),
                      ),
                      const SizedBox(width: 10),
                      // Unit
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedUnit,
                          isExpanded: true,
                          decoration: _compactDecoration(label: 'Unit'),
                          items: _units
                              .map(
                                (u) => DropdownMenuItem<String>(
                                  value: u,
                                  child: Text(
                                    u,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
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
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 3: Device Compatibility (Mobile / Laptop / Universal)
  // ---------------------------------------------------------------------------

  Widget _buildCompatibilitySection() {
    final isUniversal = _deviceType == 'universal';
    final eligibleBrands = _allDeviceBrands
        .where((b) => b.deviceType == _deviceType || b.deviceType == 'both')
        .toList();

    // Ensure active brand filter belongs to current device type
    final int? effectiveBrandId =
        (_activeDeviceBrandId != null &&
            eligibleBrands.any((b) => b.id == _activeDeviceBrandId))
        ? _activeDeviceBrandId
        : null;

    final query = _modelSearchController.text.trim().toLowerCase();
    final visibleModels = _allDeviceModels.where((m) {
      if (m.deviceType != _deviceType) return false;
      if (effectiveBrandId != null && m.brandId != effectiveBrandId) {
        return false;
      }
      if (query.isEmpty) return true;
      return m.name.toLowerCase().contains(query) ||
          m.brandName.toLowerCase().contains(query) ||
          m.fullLabel.toLowerCase().contains(query);
    }).toList();

    final selectedModels = _allDeviceModels
        .where(
          (m) =>
              m.id != null &&
              m.deviceType == _deviceType &&
              _selectedModelIds.contains(m.id),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Clean Segmented Selector
        Row(
          children: [
            _deviceTypeSegment(
              value: 'mobile',
              label: 'Mobile',
              icon: Icons.smartphone_outlined,
            ),
            const SizedBox(width: 8),
            _deviceTypeSegment(
              value: 'laptop',
              label: 'Laptop',
              icon: Icons.laptop_mac_outlined,
            ),
            const SizedBox(width: 8),
            _deviceTypeSegment(
              value: 'universal',
              label: 'Universal',
              icon: Icons.all_inclusive_rounded,
            ),
          ],
        ),

        const SizedBox(height: 12),

        if (isUniversal)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: AppTheme.subtlePanelDecoration(),
            child: const Text(
              'Compatible with multiple devices or standard connections.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          )
        else ...[
          // Device Brand + Model Search Row
          Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int?>(
                        key: ValueKey('devbrand-$_deviceType-$effectiveBrandId'),
                        initialValue: effectiveBrandId,
                        isExpanded: true,
                        decoration: _compactDecoration(label: 'Device Brand'),
                        items: [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text(
                              'All ${_deviceType == 'laptop' ? 'Laptop' : 'Mobile'} Brands',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                          ...eligibleBrands.map(
                            (b) => DropdownMenuItem<int?>(
                              value: b.id,
                              child: Text(
                                b.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() => _activeDeviceBrandId = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Add device brand',
                      child: SizedBox(
                        height: 40,
                        width: 36,
                        child: OutlinedButton(
                          onPressed: _quickAddDeviceBrandDialog,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                          ),
                          child: const Icon(
                            Icons.add_rounded,
                            size: 17,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _modelSearchController,
                        style: const TextStyle(fontSize: 12.5),
                        onChanged: (_) => setState(() {}),
                        decoration: _compactDecoration(
                          label: 'Search Compatible Model(s)',
                          hint: _deviceType == 'laptop'
                              ? 'e.g. MacBook, XPS, ThinkPad'
                              : 'e.g. iPhone 16, Galaxy S24',
                          suffixIcon: _modelSearchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                  ),
                                  onPressed: () {
                                    _modelSearchController.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Add new compatible model',
                      child: SizedBox(
                        height: 40,
                        child: OutlinedButton.icon(
                          onPressed: _quickAddDeviceModelDialog,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          icon: const Icon(
                            Icons.add_rounded,
                            size: 15,
                            color: AppColors.primaryDark,
                          ),
                          label: const Text(
                            'Model',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Multi-select Compatible Models Box
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 132),
            padding: const EdgeInsets.all(10),
            decoration: AppTheme.subtlePanelDecoration(),
            child: visibleModels.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No matching device models. Click + Model to add one.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: visibleModels.map((model) {
                        final isSelected =
                            model.id != null &&
                            _selectedModelIds.contains(model.id);
                        return InkWell(
                          onTap: () {
                            if (model.id == null) return;
                            setState(() {
                              if (isSelected) {
                                _selectedModelIds.remove(model.id);
                              } else {
                                _selectedModelIds.add(model.id!);
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.cardBorder,
                              ),
                            ),
                            child: Text(
                              model.fullLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
          ),

          if (selectedModels.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Selected (${selectedModels.length}):',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                ...selectedModels.map(
                  (m) => Container(
                    padding: const EdgeInsets.only(
                      left: 7,
                      right: 4,
                      top: 2.5,
                      bottom: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: AppColors.accentSoft),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          m.fullLabel,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () =>
                              setState(() => _selectedModelIds.remove(m.id)),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Widget _deviceTypeSegment({
    required String value,
    required String label,
    required IconData icon,
  }) {
    final active = _deviceType == value;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _userPickedDeviceType = true;
            _deviceType = value;
            _activeDeviceBrandId = null;
            _modelSearchController.clear();
          });
        },
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? AppColors.secondary : AppColors.background,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: active ? AppColors.secondary : AppColors.cardBorder,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? AppColors.accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section 4: Category-Specific Specifications (Optional)
  // ---------------------------------------------------------------------------

  Widget _buildSpecificationsSection() {
    final keys = ProductSpecifications.relevantKeysForCategory(
      _selectedCategory,
    );

    if (keys.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: AppTheme.subtlePanelDecoration(),
        child: const Text(
          'Select a category above to view relevant specification fields.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      );
    }

    final fields = keys.map(_buildSpecFieldForKey).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: fields
              .map(
                (field) => SizedBox(
                  width: fields.length == 1 ? constraints.maxWidth : colWidth,
                  child: field,
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildSpecFieldForKey(String key) {
    switch (key) {
      case 'connector_type':
        return TextFormField(
          controller: _connectorCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Connector Type',
            hint: 'e.g. USB-C, Lightning, 3.5mm, Barrel Pin',
          ),
        );
      case 'wattage':
        return TextFormField(
          controller: _wattageCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Wattage',
            hint: 'e.g. 20W, 30W PD, 65W GaN',
          ),
        );
      case 'cable_length':
        return TextFormField(
          controller: _cableLengthCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Cable Length',
            hint: 'e.g. 1m, 1.5m, 2m',
          ),
        );
      case 'capacity':
        return TextFormField(
          controller: _capacityCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Capacity',
            hint: 'e.g. 10000mAh, 20000mAh, 512GB, 16GB',
          ),
        );
      case 'output':
        return TextFormField(
          controller: _outputCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Output',
            hint: 'e.g. 22.5W Fast Charge, 65W PD',
          ),
        );
      case 'connection_type':
        return TextFormField(
          controller: _connectionTypeCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Connection Type',
            hint: 'e.g. Wired, Bluetooth 5.3, 2.4GHz Wireless',
          ),
        );
      case 'protector_type':
        return TextFormField(
          controller: _protectorTypeCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Protector Type',
            hint: 'e.g. 9H Tempered Glass, Matte, Privacy',
          ),
        );
      case 'laptop_size':
        return TextFormField(
          controller: _laptopSizeCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Laptop Size',
            hint: 'e.g. 13"–14", 15.6", 17"',
          ),
        );
      case 'interface_type':
        return TextFormField(
          controller: _interfaceTypeCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Interface',
            hint: 'e.g. USB-A, USB-C, NVMe PCIe, SATA',
          ),
        );
      case 'accessory_type':
        return TextFormField(
          controller: _accessoryTypeCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Type',
            hint: 'e.g. M.2 SSD, 2.5" Enclosure, DDR4 RAM',
          ),
        );
      case 'material':
        return TextFormField(
          controller: _materialCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Material',
            hint: 'e.g. Silicone, TPU, Nylon, Aluminum',
          ),
        );
      case 'color':
      default:
        return TextFormField(
          controller: _colorCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: _compactDecoration(
            label: 'Color',
            hint: 'e.g. Black, White, Transparent',
          ),
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Section 5: Product Identification (SKU & Barcode)
  // ---------------------------------------------------------------------------

  Widget _buildIdentificationSection() {
    return Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: _skuController,
            style: const TextStyle(
              fontSize: 12.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            decoration: _compactDecoration(
              label: 'SKU',
              hint: 'Auto-generate or enter SKU',
              suffixIcon: IconButton(
                tooltip: 'Auto-generate SKU',
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 17,
                  color: AppColors.primaryDark,
                ),
                onPressed: _generateSku,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: _barcodeController,
            style: const TextStyle(
              fontSize: 12.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            decoration: _compactDecoration(
              label: 'Barcode (Optional)',
              hint: 'Scan or generate barcode',
              suffixIcon: IconButton(
                tooltip: 'Generate barcode',
                icon: const Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 17,
                  color: AppColors.primaryDark,
                ),
                onPressed: _generateBarcode,
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 6: Product Variants (Collapsed by default)
  // ---------------------------------------------------------------------------

  Widget _buildVariantsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.layers_outlined,
              size: 16,
              color: AppColors.secondary,
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Product Variants (Optional)',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    'Use variants for different colors, connectors or other sellable options.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => _openAddVariantDialog(),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(
                Icons.add_rounded,
                size: 15,
                color: AppColors.primaryDark,
              ),
              label: const Text('Add Variant'),
            ),
          ],
        ),
        if (_showVariantsSection && _sellableVariants.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            decoration: AppTheme.subtlePanelDecoration(),
            child: Column(
              children: [
                for (int idx = 0; idx < _sellableVariants.length; idx++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _sellableVariants[idx].displaySummary,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                'Stock: ${_sellableVariants[idx].stockQuantity}'
                                '${_sellableVariants[idx].sku != null ? ' • SKU: ${_sellableVariants[idx].sku}' : ''}'
                                '${_sellableVariants[idx].barcode != null ? ' • Barcode: ${_sellableVariants[idx].barcode}' : ''}'
                                '${_sellableVariants[idx].priceAdjustment != 0 ? ' • Adj: ${_sellableVariants[idx].priceAdjustment > 0 ? '+' : ''}${DashboardFormatters.currency(_sellableVariants[idx].priceAdjustment)}' : ''}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit variant',
                          icon: const Icon(
                            Icons.edit_outlined,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openAddVariantDialog(
                            existing: _sellableVariants[idx],
                            editIndex: idx,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove variant',
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: AppColors.danger,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            setState(() {
                              _sellableVariants.removeAt(idx);
                              if (_sellableVariants.isEmpty) {
                                _showVariantsSection = false;
                              }
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  if (idx < _sellableVariants.length - 1)
                    const Divider(height: 1, color: AppColors.cardBorder),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 7: Stock & Pricing (Opening Stock, Min Stock, Purchase, Selling + Margin)
  // ---------------------------------------------------------------------------

  Widget _buildStockAndPricingSection({required bool isEditing}) {
    final buy = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
    final sell = double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
    final margin = sell - buy;
    final marginPct = buy > 0 ? (margin / buy) * 100.0 : 0.0;
    final hasPrices = buy > 0 || sell > 0;

    final Color marginColor = !hasPrices
        ? AppColors.textSecondary
        : (margin > 0
              ? AppColors.success
              : (margin < 0 ? AppColors.danger : AppColors.textPrimary));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _quantityController,
                keyboardType: TextInputType.number,
                inputFormatters: _intFormatters,
                style: const TextStyle(
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _compactDecoration(
                  label: isEditing ? 'Current Stock *' : 'Opening Stock *',
                ),
                validator: (v) {
                  final parsed = int.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Enter 0 or higher.';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _minStockController,
                keyboardType: TextInputType.number,
                inputFormatters: _intFormatters,
                style: const TextStyle(
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _compactDecoration(label: 'Minimum Stock *'),
                validator: (v) {
                  final parsed = int.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Enter 0 or higher.';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _buyPriceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _decimalFormatters,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _compactDecoration(
                  label: 'Purchase Price *',
                  prefixText: '${AppStrings.currency} ',
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Enter valid price.';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextFormField(
                controller: _sellPriceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: _decimalFormatters,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 13,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _compactDecoration(
                  label: 'Selling Price *',
                  prefixText: '${AppStrings.currency} ',
                ),
                validator: (v) {
                  final parsed = double.tryParse(v?.trim() ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Enter valid price.';
                  }
                  return null;
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Compact Automatic Estimated Margin Strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: hasPrices && margin > 0
                ? AppColors.successLight
                : (hasPrices && margin < 0
                      ? AppColors.dangerLight
                      : AppColors.background),
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(
              color: hasPrices && margin > 0
                  ? AppColors.success.withValues(alpha: 0.25)
                  : (hasPrices && margin < 0
                        ? AppColors.danger.withValues(alpha: 0.3)
                        : AppColors.cardBorder),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Estimated Margin',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                '${margin > 0 ? '+' : ''}${DashboardFormatters.currency(margin)} (${marginPct.toStringAsFixed(1)}%)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: marginColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section 8: Additional Details (Collapsed optional notes)
  // ---------------------------------------------------------------------------

  Widget _buildAdditionalDetailsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () =>
              setState(() => _showAdditionalDetails = !_showAdditionalDetails),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                const Icon(
                  Icons.description_outlined,
                  size: 16,
                  color: AppColors.secondary,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Additional Details',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Text(
                  _showAdditionalDetails ? 'Hide' : 'Optional',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _showAdditionalDetails
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (_showAdditionalDetails) ...[
          const SizedBox(height: 10),
          TextFormField(
            controller: _descController,
            maxLines: 3,
            style: const TextStyle(fontSize: 12.5),
            decoration: _compactDecoration(
              label: 'Notes (Optional)',
              hint: 'Add supplier warranty notes or packaging details...',
            ),
          ),
        ],
      ],
    );
  }
}
