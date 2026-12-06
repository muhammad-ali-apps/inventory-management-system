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
import '../utils/inventory_exceptions.dart';
import '../utils/stock_utils.dart';
import 'brand_management_dialog.dart';
import 'category_management_dialog.dart';

/// Clean, beginner-friendly desktop Add / Edit Product dialog organized into
/// three sections: Product Information, Stock & Pricing, and collapsible More Options.
class ProductFormDialog extends StatefulWidget {
  final Product? product; // null for add, non-null for edit
  final VoidCallback onSaved;

  const ProductFormDialog({super.key, this.product, required this.onSaved});

  static Future<void> show(
    BuildContext context, {
    Product? product,
    required VoidCallback onSaved,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          ProductFormDialog(product: product, onSaved: onSaved),
    );
  }

  @override
  State<ProductFormDialog> createState() => _ProductFormDialogState();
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
  static const List<String> _units = [
    'Pcs',
    'Box',
    'Pack',
    'Set',
    'Pair',
    'Meter',
    'Kg',
    'Roll',
  ];

  // Section A: Product Information
  late TextEditingController _nameController;
  String? _selectedCategory;
  String? _selectedBrand;
  bool _categoryValidationError = false;

  // Section B: Stock & Pricing
  late TextEditingController _quantityController;
  late TextEditingController _minStockController;
  late TextEditingController _buyPriceController;
  late TextEditingController _sellPriceController;

  // Section C: More Options (always visible)
  late TextEditingController _skuController;
  late TextEditingController _barcodeController;
  bool _userEditedSku = false;
  late final String _skuSuffix;
  String _selectedUnit = 'Pcs';
  String? _imagePath;

  // Device compatibility (shown inside More Options only for accessory categories)
  String _deviceType = 'mobile'; // 'mobile', 'laptop', 'universal'
  bool _userPickedDeviceType = false;
  List<AccessoryCategory> _categories = [];
  List<String> _brands = [];
  List<DeviceBrand> _allDeviceBrands = [];
  List<DeviceModel> _allDeviceModels = [];
  int? _activeDeviceBrandId;
  final Set<int> _selectedModelIds = {};
  final TextEditingController _modelSearchController = TextEditingController();

  // Context-aware optional specifications
  late TextEditingController _connectorCtrl;
  late TextEditingController _wattageCtrl;
  late TextEditingController _cableLengthCtrl;
  late TextEditingController _colorCtrl;
  late TextEditingController _sizeCtrl;
  late TextEditingController _capacityCtrl;
  late TextEditingController _materialCtrl;
  late TextEditingController _outputCtrl;
  late TextEditingController _connectionTypeCtrl;
  late TextEditingController _protectorTypeCtrl;
  late TextEditingController _laptopSizeCtrl;
  late TextEditingController _interfaceTypeCtrl;
  late TextEditingController _accessoryTypeCtrl;
  String? _preservedWarranty;

  // Variants
  List<SellableProductVariant> _sellableVariants = [];

  bool _isLoadingMeta = true;
  bool _metaLoadFailed = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    final specs = p?.specifications ?? const ProductSpecifications();
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    _skuSuffix = ts.substring(ts.length - 5);

    _nameController = TextEditingController(text: p?.name ?? '');
    _selectedCategory = (p?.category?.trim().isNotEmpty ?? false)
        ? p!.category!.trim()
        : null;
    _selectedBrand = (p?.brand?.trim().isNotEmpty ?? false)
        ? p!.brand!.trim()
        : null;
    final existingUnit = p?.unit.trim() ?? '';
    _selectedUnit = existingUnit.isNotEmpty ? existingUnit : 'Pcs';
    _imagePath = p?.imagePath;

    if (p != null) {
      _deviceType = p.deviceType;
      _userPickedDeviceType = true;
    } else {
      _deviceType = 'universal';
    }

    _connectorCtrl = TextEditingController(text: specs.connectorType ?? '');
    _wattageCtrl = TextEditingController(text: specs.wattage ?? '');
    _cableLengthCtrl = TextEditingController(text: specs.cableLength ?? '');
    _colorCtrl = TextEditingController(text: specs.color ?? '');
    _sizeCtrl = TextEditingController(text: specs.size ?? '');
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

    final existingSku = p?.sku?.trim() ?? '';
    _userEditedSku = p != null && existingSku.isNotEmpty;
    _skuController = TextEditingController(
      text: p != null ? existingSku : 'PRD-$_skuSuffix',
    );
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

    _nameController.addListener(_syncAutoSkuFromName);
    _loadMetadata();
  }

  String _formatCleanPrice(double price) {
    if (price == price.roundToDouble()) return price.toStringAsFixed(0);
    return price.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _nameController.removeListener(_syncAutoSkuFromName);
    _nameController.dispose();
    _modelSearchController.dispose();
    _connectorCtrl.dispose();
    _wattageCtrl.dispose();
    _cableLengthCtrl.dispose();
    _colorCtrl.dispose();
    _sizeCtrl.dispose();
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
    super.dispose();
  }

  void _syncAutoSkuFromName() {
    if (widget.product != null || _userEditedSku) return;
    final clean = _nameController.text.trim().replaceAll(
      RegExp(r'[^A-Za-z0-9]'),
      '',
    );
    final prefix = clean.isNotEmpty
        ? clean.substring(0, clean.length >= 3 ? 3 : clean.length).toUpperCase()
        : 'PRD';
    final nextSku = '$prefix-$_skuSuffix';
    if (_skuController.text != nextSku) {
      _skuController.text = nextSku;
    }
  }

  Future<void> _loadMetadata() async {
    try {
      final results = await Future.wait<dynamic>([
        _compatRepo.getCategories(),
        _compatRepo.getManagedBrands(),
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
      final brands = results[1] as List<String>;
      final deviceBrands = results[2] as List<DeviceBrand>;
      final models = results[3] as List<DeviceModel>;
      final existingModels = results[4] as List<DeviceModel>;
      final existingVariants = results[5] as List<SellableProductVariant>;

      setState(() {
        _categories = cats;
        _brands = brands;
        _allDeviceBrands = deviceBrands;
        _allDeviceModels = models;
        for (final m in existingModels) {
          if (m.id != null) _selectedModelIds.add(m.id!);
        }
        if (existingModels.isNotEmpty) {
          _activeDeviceBrandId = existingModels.first.brandId;
        }
        _sellableVariants = List.from(existingVariants);
        if (_sellableVariants.isNotEmpty) {
          _quantityController.text = StockUtils.sumVariantStock(
            _sellableVariants,
          ).toString();
        }
        _metaLoadFailed = false;
        _isLoadingMeta = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _metaLoadFailed = true;
          _isLoadingMeta = false;
        });
      }
    }
  }

  Future<void> _refreshCategoriesAndKeepSelection() async {
    final refreshed = await _compatRepo.getCategories();
    if (!mounted) return;
    setState(() {
      _categories = refreshed;
      if (_selectedCategory != null &&
          !_categories.any(
            (c) => c.name.toLowerCase() == _selectedCategory!.toLowerCase(),
          )) {
        _selectedCategory = null;
      }
    });
  }

  Future<void> _refreshBrandsAndKeepSelection() async {
    final refreshed = await _compatRepo.getManagedBrands();
    if (!mounted) return;
    setState(() {
      _brands = refreshed;
      if (_selectedBrand != null &&
          !_brands.any(
            (b) => b.toLowerCase() == _selectedBrand!.toLowerCase(),
          )) {
        _selectedBrand = null;
      }
    });
  }

  AccessoryCategory? get _selectedCategoryRecord {
    if (_selectedCategory == null) return null;
    for (final c in _categories) {
      if (c.name.toLowerCase() == _selectedCategory!.toLowerCase()) {
        return c;
      }
    }
    return null;
  }

  bool get _isClothingSelected =>
      ProductSpecifications.isClothingCategory(_selectedCategory);

  /// Shows device compatibility inside More Options only when the selected
  /// category is a mobile/laptop accessory or the product already has models linked.
  bool get _shouldShowDeviceCompatibility {
    if (_selectedModelIds.isNotEmpty) return true;
    if (_isClothingSelected) return false;
    final rec = _selectedCategoryRecord;
    if (rec != null) {
      return rec.groupType == 'mobile' || rec.groupType == 'laptop';
    }
    return false;
  }

  void _onCategoryChanged(String? newCategory) {
    setState(() {
      _selectedCategory = newCategory;
      _categoryValidationError = false;
      if (!_userPickedDeviceType && newCategory != null) {
        final rec = _selectedCategoryRecord;
        if (rec != null &&
            (rec.groupType == 'mobile' || rec.groupType == 'laptop')) {
          _deviceType = rec.groupType;
          _activeDeviceBrandId = null;
        } else {
          _deviceType = 'universal';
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
        : 'PRD';
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final suffix = ts.substring(ts.length - 5);
    setState(() {
      _userEditedSku = true;
      _skuController.text = '$prefix-$suffix';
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
    String group = _deviceType == 'laptop'
        ? 'laptop'
        : (_deviceType == 'mobile' ? 'mobile' : 'other');
    String? errorText;

    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: const Text(
            'Add New Category',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Category Name *',
                    hintText: 'e.g. Chargers, Shirts, Cables',
                    errorText: errorText,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: group,
                  decoration: const InputDecoration(
                    labelText: 'Type',
                    isDense: true,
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
                      child: Text('General / Other'),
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
      setState(() => _categories = refreshed);
      _onCategoryChanged(created);
    }
  }

  Future<void> _quickAddBrandDialog() async {
    final nameCtrl = TextEditingController();
    String? errorText;

    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: const Text(
            'Add New Brand',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 340,
            child: TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Brand Name *',
                hintText: 'e.g. Samsung, Anker, Nike',
                errorText: errorText,
                isDense: true,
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
                if (trimmed.isEmpty) {
                  setDialogState(() => errorText = 'Brand name is required.');
                  return;
                }
                final res = await _compatRepo.addProductBrand(trimmed);
                if (!ctx.mounted) return;
                if (res == -1) {
                  setDialogState(
                    () => errorText = 'Brand "$trimmed" already exists.',
                  );
                  return;
                }
                Navigator.pop(ctx, trimmed);
              },
              child: const Text('Add Brand'),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();

    if (created != null && mounted) {
      final refreshed = await _compatRepo.getManagedBrands();
      if (!mounted) return;
      setState(() {
        _brands = refreshed;
        _selectedBrand = created;
      });
    }
  }

  Future<void> _quickAddDeviceBrandDialog() async {
    final nameCtrl = TextEditingController();
    final targetType = _deviceType == 'laptop' ? 'laptop' : 'mobile';

    final added = await showDialog<DeviceBrand>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: const BorderSide(color: AppColors.cardBorder),
        ),
        title: const Text(
          'Add Device Brand',
          style: AppTheme.cardTitleStyle,
        ),
        content: SizedBox(
          width: 340,
          child: TextField(
            controller: nameCtrl,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Device Brand *',
              hintText: targetType == 'laptop'
                  ? 'e.g. Dell, HP, Lenovo'
                  : 'e.g. Apple, Samsung, Xiaomi',
              isDense: true,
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
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: Text(
            'Add ${targetType == 'laptop' ? 'Laptop' : 'Mobile'} Model',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: selectedBrandId,
                  decoration: const InputDecoration(
                    labelText: 'Device Brand',
                    isDense: true,
                  ),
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
                    isDense: true,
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
    final isClothing = _isClothingSelected;
    final showAccessoryAttrs = _shouldShowDeviceCompatibility;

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

    String? variantNameError;

    Widget buildVariantField({
      required String label,
      required TextEditingController controller,
      String? hint,
      bool required = false,
      bool autofocus = false,
      TextInputType? keyboardType,
      List<TextInputFormatter>? inputFormatters,
      String? errorText,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFieldLabel(label, required: required),
          TextField(
            controller: controller,
            autofocus: autofocus,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.textPrimary,
            ),
            decoration: _inputDecoration(hint: hint).copyWith(
              errorText: errorText,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 10,
              ),
            ),
          ),
        ],
      );
    }

    final result = await showDialog<SellableProductVariant>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          title: Text(
            existing == null ? 'Add Variant' : 'Edit Variant',
            style: AppTheme.cardTitleStyle,
          ),
          content: SizedBox(
            width: 370,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  buildVariantField(
                    label: 'Variant Name',
                    required: true,
                    autofocus: true,
                    controller: labelCtrl,
                    hint: isClothing
                        ? 'e.g. Black / Large'
                        : 'e.g. Black / USB-C',
                    errorText: variantNameError,
                  ),
                  const SizedBox(height: 11),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: buildVariantField(
                          label: 'Color',
                          controller: colorCtrl,
                          hint: 'e.g. Black',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: buildVariantField(
                          label: isClothing ? 'Size' : 'Option',
                          controller: otherCtrl,
                          hint: isClothing ? 'e.g. M, L, XL' : 'e.g. Matte',
                        ),
                      ),
                    ],
                  ),
                  if (showAccessoryAttrs) ...[
                    const SizedBox(height: 11),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: buildVariantField(
                            label: 'Connector',
                            controller: connCtrl,
                            hint: 'e.g. USB-C',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: buildVariantField(
                            label: 'Cable Length',
                            controller: lenCtrl,
                            hint: 'e.g. 2m',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: buildVariantField(
                            label: 'Wattage',
                            controller: wattCtrl,
                            hint: 'e.g. 65W',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: buildVariantField(
                            label: 'Variant SKU',
                            controller: skuCtrl,
                            hint: 'Optional',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: buildVariantField(
                            label: 'Variant Barcode',
                            controller: barcodeCtrl,
                            hint: 'Optional',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: buildVariantField(
                            label: 'Stock Quantity',
                            controller: qtyCtrl,
                            hint: '0',
                            keyboardType: TextInputType.number,
                            inputFormatters: _intFormatters,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    buildVariantField(
                      label: 'Price Adjustment (${AppStrings.currency})',
                      controller: priceAdjCtrl,
                      hint: 'e.g. +100 or -50',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 11),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: buildVariantField(
                            label: 'Variant SKU',
                            controller: skuCtrl,
                            hint: 'Optional',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: buildVariantField(
                            label: 'Variant Barcode',
                            controller: barcodeCtrl,
                            hint: 'Optional',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: buildVariantField(
                            label: 'Stock Quantity',
                            controller: qtyCtrl,
                            hint: '0',
                            keyboardType: TextInputType.number,
                            inputFormatters: _intFormatters,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: buildVariantField(
                            label: 'Price Diff (${AppStrings.currency})',
                            controller: priceAdjCtrl,
                            hint: 'e.g. +100',
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                              signed: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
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
                if (finalLabel.isEmpty) {
                  setDialogState(
                    () => variantNameError = 'Enter a variant name.',
                  );
                  return;
                }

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
                    buyingPrice: existing?.buyingPrice,
                  ),
                );
              },
              child: Text(existing == null ? 'Add Variant' : 'Update Variant'),
            ),
          ],
        ),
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
        if (editIndex != null) {
          _sellableVariants[editIndex] = result;
        } else {
          _sellableVariants.add(result);
        }
        final totalVariantStock = StockUtils.sumVariantStock(_sellableVariants);
        _quantityController.text = totalVariantStock.toString();
      });
    }
  }

  Future<void> _save() async {
    if (_isSaving || _isLoadingMeta) return;
    if (widget.product != null && _metaLoadFailed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to save because existing product variants failed to load. Close and reopen to retry.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final hasCategory =
        _selectedCategory != null && _selectedCategory!.trim().isNotEmpty;
    if (!hasCategory) {
      setState(() => _categoryValidationError = true);
    }
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid || !hasCategory) return;

    setState(() => _isSaving = true);
    try {
      final buyPrice = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
      final sellPrice =
          double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
      final quantity = int.tryParse(_quantityController.text.trim()) ?? 0;
      final minStock = int.tryParse(_minStockController.text.trim()) ?? 5;
      final maxStock = widget.product?.maxStockLevel ?? 100;

      String? cleanText(TextEditingController c) =>
          c.text.trim().isNotEmpty ? c.text.trim() : null;

      final specs = ProductSpecifications(
        connectorType: cleanText(_connectorCtrl),
        wattage: cleanText(_wattageCtrl),
        cableLength: cleanText(_cableLengthCtrl),
        color: cleanText(_colorCtrl),
        size: cleanText(_sizeCtrl),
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

      final brandValue =
          (_selectedBrand != null && _selectedBrand!.trim().isNotEmpty)
          ? _selectedBrand!.trim()
          : null;
      if (brandValue != null) {
        await _compatRepo.addProductBrand(brandValue);
      }

      final updatedProduct = Product(
        id: widget.product?.id,
        name: _nameController.text.trim(),
        sku: cleanText(_skuController),
        barcode: cleanText(_barcodeController),
        category: _selectedCategory!.trim(),
        brand: brandValue,
        unit: _selectedUnit,
        currentQuantity: quantity,
        minStockLevel: minStock,
        maxStockLevel: maxStock,
        buyingPrice: buyPrice,
        sellingPrice: sellPrice,
        imagePath: _imagePath,
        deviceType: _shouldShowDeviceCompatibility ? _deviceType : 'universal',
        specificationsJson: specs.toJsonString(),
        description: widget.product?.description,
        createdAt: widget.product?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Keep legacy variants_json synced for POS & Invoice compatibility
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

      final List<int> modelIdsToSave =
          (!_shouldShowDeviceCompatibility || _deviceType == 'universal')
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
      await _productRepo.saveProductWithDetails(
        product: updatedProduct,
        deviceModelIds: modelIdsToSave,
        variants: _sellableVariants,
      );

      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.product == null
                  ? 'Product "${updatedProduct.name}" added.'
                  : 'Product "${updatedProduct.name}" updated.',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } on RecordInUseException catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final cleanMsg = e
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving product: $cleanMsg'),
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
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 660,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Premium Dark Navy Header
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
                    child: Text(
                      isEditing ? 'Edit Product' : 'Add New Product',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Form Body
            Flexible(
              child: _isLoadingMeta
                  ? const SizedBox(
                      height: 220,
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Section A: Product Information
                            _buildSectionTitle('Product Information'),
                            const SizedBox(height: 12),
                            _buildProductInfoSection(),

                            const SizedBox(height: 20),

                            // Section B: Stock & Pricing
                            _buildSectionTitle('Stock & Pricing'),
                            const SizedBox(height: 12),
                            _buildStockAndPricingSection(isEditing: isEditing),

                            const SizedBox(height: 18),

                            // Additional Product Fields (SKU, Barcode, Unit, Image, Specs, Variants)
                            _buildMoreOptionsSection(),
                          ],
                        ),
                      ),
                    ),
            ),

            // Fixed Footer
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
                    onPressed: (_isSaving || _isLoadingMeta) ? null : _save,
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
                    label: Text(_isSaving ? 'Saving...' : 'Save Product'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
        letterSpacing: -0.1,
      ),
    );
  }

  Widget _buildFieldLabel(
    String label, {
    bool required = false,
    bool optional = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
          children: [
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (!required && optional)
              const TextSpan(
                text: ' (Optional)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    String? hint,
    Widget? suffixIcon,
    String? prefixText,
  }) {
    return InputDecoration(
      hintText: hint,
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      suffixIcon: suffixIcon,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.4),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section A: Product Information
  // ---------------------------------------------------------------------------

  Widget _buildProductInfoSection() {
    final categoryNames = <String>[
      ..._categories.map((c) => c.name),
      if (_selectedCategory != null &&
          !_categories.any(
            (c) => c.name.toLowerCase() == _selectedCategory!.toLowerCase(),
          ))
        _selectedCategory!,
    ];

    final brandNames = <String>[
      ..._brands,
      if (_selectedBrand != null &&
          !_brands.any(
            (b) => b.toLowerCase() == _selectedBrand!.toLowerCase(),
          ))
        _selectedBrand!,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel('Product Name', required: true),
        TextFormField(
          controller: _nameController,
          autofocus: widget.product == null,
          style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
          decoration: _inputDecoration(hint: 'e.g. Fast Charger 30W'),
          validator: (v) => (v == null || v.trim().isEmpty)
              ? 'Product name is required.'
              : null,
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 460;
            final categoryField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildFieldLabel('Category', required: true),
                _SearchableTaxonomyPicker(
                  value: _selectedCategory,
                  placeholder: 'Select category',
                  searchHint: 'Search categories...',
                  options: categoryNames,
                  allowClear: false,
                  hasError: _categoryValidationError,
                  addActionLabel: '+ Add New Category',
                  manageActionLabel: 'Manage Categories',
                  onChanged: _onCategoryChanged,
                  onAddNew: _quickAddCategoryDialog,
                  onManage: () => CategoryManagementDialog.show(
                    context,
                    onChanged: _refreshCategoriesAndKeepSelection,
                  ),
                ),
                if (_categoryValidationError)
                  const Padding(
                    padding: EdgeInsets.only(top: 5, left: 4),
                    child: Text(
                      'Category is required.',
                      style: TextStyle(fontSize: 11.5, color: AppColors.danger),
                    ),
                  ),
              ],
            );

            final brandField = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildFieldLabel('Brand'),
                _SearchableTaxonomyPicker(
                  value: _selectedBrand,
                  placeholder: 'Select brand (optional)',
                  searchHint: 'Search brands...',
                  options: brandNames,
                  allowClear: true,
                  hasError: false,
                  addActionLabel: '+ Add New Brand',
                  manageActionLabel: 'Manage Brands',
                  onChanged: (v) => setState(() => _selectedBrand = v),
                  onAddNew: _quickAddBrandDialog,
                  onManage: () => BrandManagementDialog.show(
                    context,
                    onChanged: _refreshBrandsAndKeepSelection,
                  ),
                ),
              ],
            );

            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  categoryField,
                  const SizedBox(height: 12),
                  brandField,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: categoryField),
                const SizedBox(width: 14),
                Expanded(child: brandField),
              ],
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section B: Stock & Pricing
  // ---------------------------------------------------------------------------

  Widget _buildStockAndPricingSection({required bool isEditing}) {
    final buy = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
    final sell = double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
    final profit = sell - buy;
    final marginPct = buy > 0 ? (profit / buy) * 100.0 : 0.0;
    final hasPrices = buy > 0 || sell > 0;

    final Color profitColor = !hasPrices
        ? AppColors.textSecondary
        : (profit > 0
              ? AppColors.success
              : (profit < 0 ? AppColors.danger : AppColors.textPrimary));

    Widget buildNumberField({
      required String label,
      required TextEditingController controller,
      required List<TextInputFormatter> formatters,
      bool required = false,
      bool decimal = false,
      bool readOnly = false,
      String? prefixText,
      String? hint,
      String? helperText,
      ValueChanged<String>? onChanged,
      FormFieldValidator<String>? validator,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFieldLabel(label, required: required),
          TextFormField(
            controller: controller,
            readOnly: readOnly,
            keyboardType: decimal
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.number,
            inputFormatters: formatters,
            onChanged: onChanged,
            style: TextStyle(
              fontSize: 13,
              color: readOnly ? AppColors.textSecondary : AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: _inputDecoration(
              prefixText: prefixText,
              hint: hint,
            ).copyWith(helperText: helperText),
            validator: validator,
          ),
        ],
      );
    }

    final hasVariants = _sellableVariants.isNotEmpty;
    final openingStockField = buildNumberField(
      label: isEditing ? 'Current Stock' : 'Opening Stock',
      controller: _quantityController,
      formatters: _intFormatters,
      readOnly: hasVariants,
      hint: '0',
      helperText: hasVariants ? 'Auto-summed from variants' : null,
      validator: (v) {
        final parsed = int.tryParse(v?.trim() ?? '');
        if (parsed == null || parsed < 0) return 'Enter 0 or more';
        return null;
      },
    );

    final minStockField = buildNumberField(
      label: 'Minimum Stock',
      controller: _minStockController,
      formatters: _intFormatters,
      hint: '5',
      validator: (v) {
        final parsed = int.tryParse(v?.trim() ?? '');
        if (parsed == null || parsed < 0) return 'Enter 0 or more';
        return null;
      },
    );

    final purchasePriceField = buildNumberField(
      label: 'Purchase Price',
      required: true,
      controller: _buyPriceController,
      formatters: _decimalFormatters,
      decimal: true,
      prefixText: '${AppStrings.currency} ',
      hint: '0',
      onChanged: (_) => setState(() {}),
      validator: (v) {
        final parsed = double.tryParse(v?.trim() ?? '');
        if (parsed == null || parsed < 0) return 'Enter valid price';
        return null;
      },
    );

    final sellingPriceField = buildNumberField(
      label: 'Selling Price',
      required: true,
      controller: _sellPriceController,
      formatters: _decimalFormatters,
      decimal: true,
      prefixText: '${AppStrings.currency} ',
      hint: '0',
      onChanged: (_) => setState(() {}),
      validator: (v) {
        final parsed = double.tryParse(v?.trim() ?? '');
        if (parsed == null || parsed <= 0) return 'Enter valid price';
        return null;
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 520) {
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: openingStockField),
                      const SizedBox(width: 12),
                      Expanded(child: minStockField),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: purchasePriceField),
                      const SizedBox(width: 12),
                      Expanded(child: sellingPriceField),
                    ],
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: openingStockField),
                const SizedBox(width: 12),
                Expanded(child: minStockField),
                const SizedBox(width: 12),
                Expanded(child: purchasePriceField),
                const SizedBox(width: 12),
                Expanded(child: sellingPriceField),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        // Live Estimated Profit per Unit
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: hasPrices && profit > 0
                ? AppColors.successLight
                : (hasPrices && profit < 0
                      ? AppColors.dangerLight
                      : AppColors.background),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: hasPrices && profit > 0
                  ? AppColors.success.withValues(alpha: 0.25)
                  : (hasPrices && profit < 0
                        ? AppColors.danger.withValues(alpha: 0.3)
                        : AppColors.cardBorder),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Estimated Profit per Unit',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                hasPrices
                    ? '${profit > 0 ? '+' : ''}${DashboardFormatters.currency(profit)} (${marginPct.toStringAsFixed(1)}%)'
                    : DashboardFormatters.currency(0),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: profitColor,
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
  // Section C: More Options (Always Visible)
  // ---------------------------------------------------------------------------

  Widget _buildMoreOptionsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Identification (SKU & Barcode)
        _buildIdentificationFields(),
        const SizedBox(height: 14),

        // 2. Unit & Product Image
        _buildUnitAndImageRow(),

        // 3. Context-Aware Specifications
        if (_selectedCategory != null) ...[
          const SizedBox(height: 18),
          _buildSubLabel('Specifications'),
          const SizedBox(height: 10),
          _buildSpecificationsFields(),
        ],

        // 4. Device Compatibility (only for mobile/laptop accessory categories)
        if (_shouldShowDeviceCompatibility) ...[
          const SizedBox(height: 18),
          _buildSubLabel('Device Compatibility'),
          const SizedBox(height: 10),
          _buildCompatibilitySection(),
        ],

        // 5. Product Variants
        const SizedBox(height: 18),
        _buildVariantsSection(),
      ],
    );
  }

  Widget _buildSubLabel(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
    );
  }

  Widget _buildIdentificationFields() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFieldLabel('SKU'),
              TextFormField(
                controller: _skuController,
                onChanged: (_) => _userEditedSku = true,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _inputDecoration(
                  hint: 'Auto-generated',
                  suffixIcon: IconButton(
                    tooltip: 'Generate SKU',
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 17,
                      color: AppColors.primary,
                    ),
                    onPressed: _generateSku,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFieldLabel('Barcode'),
              TextFormField(
                controller: _barcodeController,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                decoration: _inputDecoration(
                  hint: 'Scan or generate',
                  suffixIcon: IconButton(
                    tooltip: 'Generate barcode',
                    icon: const Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 17,
                      color: AppColors.primary,
                    ),
                    onPressed: _generateBarcode,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnitAndImageRow() {
    final hasImage = _imagePath != null && File(_imagePath!).existsSync();
    final unitOptions = <String>[
      ..._units,
      if (!_units.contains(_selectedUnit)) _selectedUnit,
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFieldLabel('Unit'),
              DropdownButtonFormField<String>(
                initialValue: _selectedUnit,
                isExpanded: true,
                decoration: _inputDecoration(),
                items: unitOptions
                    .map(
                      (u) => DropdownMenuItem<String>(
                        value: u,
                        child: Text(u, style: const TextStyle(fontSize: 12.5)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedUnit = v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildFieldLabel('Product Image', optional: true),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: hasImage
                        ? Image.file(File(_imagePath!), fit: BoxFit.cover)
                        : const Icon(
                            Icons.image_outlined,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _pickImage,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      minimumSize: const Size(0, 40),
                    ),
                    child: Text(
                      hasImage ? 'Change' : 'Upload',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  if (hasImage) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () => setState(() => _imagePath = null),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text(
                        'Remove',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSpecificationsFields() {
    final keys = ProductSpecifications.relevantKeysForCategory(
      _selectedCategory,
    );
    if (keys.isEmpty) return const SizedBox.shrink();

    final fields = keys.map(_buildSpecFieldForKey).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final colWidth = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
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
    Widget specInput(
      String label,
      TextEditingController ctrl,
      String hint,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFieldLabel(label),
          TextFormField(
            controller: ctrl,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
            decoration: _inputDecoration(hint: hint),
          ),
        ],
      );
    }

    switch (key) {
      case 'connector_type':
        return specInput('Connector Type', _connectorCtrl, 'e.g. USB-C');
      case 'wattage':
        return specInput('Wattage', _wattageCtrl, 'e.g. 30W PD');
      case 'cable_length':
        return specInput('Cable Length', _cableLengthCtrl, 'e.g. 1.5m');
      case 'capacity':
        return specInput('Capacity', _capacityCtrl, 'e.g. 10000mAh');
      case 'output':
        return specInput('Output', _outputCtrl, 'e.g. 22.5W');
      case 'connection_type':
        return specInput('Connection', _connectionTypeCtrl, 'e.g. Bluetooth');
      case 'protector_type':
        return specInput('Protector Type', _protectorTypeCtrl, 'e.g. 9H Glass');
      case 'laptop_size':
        return specInput('Laptop Size', _laptopSizeCtrl, 'e.g. 15.6 inch');
      case 'interface_type':
        return specInput('Interface', _interfaceTypeCtrl, 'e.g. USB-C');
      case 'accessory_type':
        return specInput('Type', _accessoryTypeCtrl, 'e.g. M.2 SSD');
      case 'size':
        return specInput('Size', _sizeCtrl, 'e.g. S, M, L, XL');
      case 'material':
        return specInput('Material', _materialCtrl, 'e.g. Silicone, Cotton');
      case 'color':
      default:
        return specInput('Color', _colorCtrl, 'e.g. Black');
    }
  }

  Widget _buildCompatibilitySection() {
    final isUniversal = _deviceType == 'universal';
    final eligibleBrands = _allDeviceBrands
        .where((b) => b.deviceType == _deviceType || b.deviceType == 'both')
        .toList();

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
        if (!isUniversal) ...[
          const SizedBox(height: 10),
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
                        decoration: _inputDecoration(),
                        items: [
                          DropdownMenuItem<int?>(
                            value: null,
                            child: Text(
                              'All ${_deviceType == 'laptop' ? 'Laptop' : 'Mobile'} Brands',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          ...eligibleBrands.map(
                            (b) => DropdownMenuItem<int?>(
                              value: b.id,
                              child: Text(
                                b.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => _activeDeviceBrandId = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 40,
                      width: 36,
                      child: OutlinedButton(
                        onPressed: _quickAddDeviceBrandDialog,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _modelSearchController,
                        style: const TextStyle(fontSize: 12),
                        onChanged: (_) => setState(() {}),
                        decoration: _inputDecoration(
                          hint: 'Search models...',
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
                    SizedBox(
                      height: 40,
                      child: OutlinedButton.icon(
                        onPressed: _quickAddDeviceModelDialog,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        icon: const Icon(
                          Icons.add_rounded,
                          size: 15,
                          color: AppColors.primary,
                        ),
                        label: const Text(
                          'Model',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 112),
            padding: const EdgeInsets.all(8),
            decoration: AppTheme.subtlePanelDecoration(),
            child: visibleModels.isEmpty
                ? const Center(
                    child: Text(
                      'No matching models.',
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
            const SizedBox(height: 6),
            Text(
              '${selectedModels.length} model${selectedModels.length == 1 ? '' : 's'} selected',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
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
          padding: const EdgeInsets.symmetric(vertical: 7),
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
                size: 14,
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

  Widget _buildVariantsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Product Variants',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _openAddVariantDialog(),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(
                Icons.add_rounded,
                size: 15,
                color: AppColors.primary,
              ),
              label: const Text('Add Variant', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (_sellableVariants.isNotEmpty) ...[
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
                                '${_sellableVariants[idx].priceAdjustment != 0 ? ' • ${_sellableVariants[idx].priceAdjustment > 0 ? '+' : ''}${DashboardFormatters.currency(_sellableVariants[idx].priceAdjustment)}' : ''}',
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
                          onPressed: () => setState(() {
                            _sellableVariants.removeAt(idx);
                            if (_sellableVariants.isNotEmpty) {
                              _quantityController.text =
                                  StockUtils.sumVariantStock(
                                    _sellableVariants,
                                  ).toString();
                            }
                          }),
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
}

/// Searchable desktop dropdown for Category and Brand selection.
/// Opens directly beneath the trigger field with compact rows, live search,
/// "+ Add New ..." action, and "Manage ..." shortcut.
class _SearchableTaxonomyPicker extends StatefulWidget {
  final String? value;
  final String placeholder;
  final String searchHint;
  final List<String> options;
  final bool allowClear;
  final bool hasError;
  final String addActionLabel;
  final String manageActionLabel;
  final ValueChanged<String?> onChanged;
  final VoidCallback onAddNew;
  final VoidCallback onManage;

  const _SearchableTaxonomyPicker({
    required this.value,
    required this.placeholder,
    required this.searchHint,
    required this.options,
    required this.allowClear,
    required this.hasError,
    required this.addActionLabel,
    required this.manageActionLabel,
    required this.onChanged,
    required this.onAddNew,
    required this.onManage,
  });

  @override
  State<_SearchableTaxonomyPicker> createState() =>
      _SearchableTaxonomyPickerState();
}

class _SearchableTaxonomyPickerState extends State<_SearchableTaxonomyPicker> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _layerLink = LayerLink();
  final Object _tapRegionGroupId = Object();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _isOpen = false;
  bool _isHovered = false;
  bool _openUpward = false;
  double _menuWidth = 240.0;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<String> get _filteredOptions {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.options;
    return widget.options.where((o) => o.toLowerCase().contains(q)).toList();
  }

  void _openMenu() {
    final renderObj = context.findRenderObject();
    if (renderObj is RenderBox && renderObj.hasSize) {
      final topLeft = renderObj.localToGlobal(Offset.zero);
      final size = renderObj.size;
      final screenHeight = MediaQuery.of(context).size.height;
      final spaceBelow = screenHeight - (topLeft.dy + size.height);
      _openUpward = spaceBelow < 240 && topLeft.dy > spaceBelow;
      _menuWidth = size.width < 220 ? 220.0 : size.width;
    }

    _query = '';
    _searchCtrl.clear();
    _overlayController.show();
    setState(() => _isOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isOpen) {
        _searchFocus.requestFocus();
      }
    });
  }

  void _closeMenu() {
    if (!_isOpen && !_overlayController.isShowing) return;
    _searchFocus.unfocus();
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    if (mounted && _isOpen) {
      setState(() => _isOpen = false);
    }
  }

  void _toggleMenu() {
    if (_isOpen || _overlayController.isShowing) {
      _closeMenu();
    } else {
      _openMenu();
    }
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final hasValue = widget.value != null && widget.value!.trim().isNotEmpty;
    final filtered = _filteredOptions;

    return Positioned(
      left: 0,
      top: 0,
      width: _menuWidth,
      child: CompositedTransformFollower(
        link: _layerLink,
        showWhenUnlinked: false,
        targetAnchor: _openUpward ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: _openUpward ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(0, _openUpward ? -4 : 4),
        child: TapRegion(
          groupId: _tapRegionGroupId,
          onTapOutside: (_) => _closeMenu(),
          child: Material(
            color: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            elevation: 8,
            shadowColor: AppColors.secondary.withValues(alpha: 0.16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Search Field
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                  child: TextField(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.searchHint,
                      hintStyle: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.background,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: const BorderSide(
                          color: AppColors.cardBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(7),
                        borderSide: const BorderSide(
                          color: AppColors.accent,
                          width: 1.4,
                        ),
                      ),
                    ),
                  ),
                ),

                // Scrollable Options (SingleChildScrollView + Column — zero intrinsic deadlock)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 176),
                  child: filtered.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          child: Text(
                            'No matching options',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.allowClear &&
                                  hasValue &&
                                  _query.isEmpty)
                                _buildOptionRow(
                                  label: 'None',
                                  isSelected: false,
                                  isMuted: true,
                                  onTap: () {
                                    _closeMenu();
                                    widget.onChanged(null);
                                  },
                                ),
                              ...filtered.map((opt) {
                                final isSelected =
                                    widget.value != null &&
                                    widget.value!.toLowerCase() ==
                                        opt.toLowerCase();
                                return _buildOptionRow(
                                  label: opt,
                                  isSelected: isSelected,
                                  onTap: () {
                                    _closeMenu();
                                    widget.onChanged(opt);
                                  },
                                );
                              }),
                            ],
                          ),
                        ),
                ),

                const Divider(height: 1, color: AppColors.cardBorder),

                // Pinned Footer Actions (+ Add New & Manage)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            _closeMenu();
                            widget.onAddNew();
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: Text(
                              widget.addActionLabel,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          _closeMenu();
                          widget.onManage();
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Tooltip(
                          message: widget.manageActionLabel,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            child: Text(
                              'Manage',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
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

  @override
  Widget build(BuildContext context) {
    final hasValue = widget.value != null && widget.value!.trim().isNotEmpty;

    return CompositedTransformTarget(
      link: _layerLink,
      child: TapRegion(
        groupId: _tapRegionGroupId,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: _buildOverlay,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: GestureDetector(
              onTap: _toggleMenu,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 41,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.hasError
                        ? AppColors.danger
                        : (_isOpen
                              ? AppColors.accent
                              : (_isHovered
                                    ? AppColors.borderStrong
                                    : AppColors.cardBorder)),
                    width: (_isOpen || widget.hasError) ? 1.5 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasValue ? widget.value! : widget.placeholder,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: hasValue
                              ? FontWeight.w500
                              : FontWeight.w400,
                          color: hasValue
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _isOpen ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 140),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: _isOpen
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionRow({
    required String label,
    required bool isSelected,
    bool isMuted = false,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      hoverColor: AppColors.surfaceHover,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryLight : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? AppColors.primary
                      : (isMuted ? AppColors.textMuted : AppColors.textPrimary),
                ),
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_rounded,
                size: 14,
                color: AppColors.primary,
              ),
          ],
        ),
      ),
    );
  }
}
