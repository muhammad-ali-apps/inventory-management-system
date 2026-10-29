import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';

class ProductFormDialog extends StatefulWidget {
  final Product? product; // null for add, non-null for edit
  final VoidCallback onSaved;

  const ProductFormDialog({Key? key, this.product, required this.onSaved}) : super(key: key);

  static Future<void> show(BuildContext context, {Product? product, required VoidCallback onSaved}) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => ProductFormDialog(product: product, onSaved: onSaved),
    );
  }

  @override
  _ProductFormDialogState createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<ProductFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final ProductRepository _productRepo = ProductRepository();

  late TextEditingController _nameController;
  late TextEditingController _skuController;
  late TextEditingController _barcodeController;
  late TextEditingController _categoryController;
  late TextEditingController _brandController;
  late TextEditingController _quantityController;
  late TextEditingController _minStockController;
  late TextEditingController _maxStockController;
  late TextEditingController _buyPriceController;
  late TextEditingController _sellPriceController;
  late TextEditingController _descController;

  String _selectedUnit = 'Pcs';
  String? _imagePath;
  List<ProductVariant> _variants = [];
  bool _isSaving = false;

  final List<String> _units = ['Pcs', 'Box', 'Kg', 'Meter', 'Set', 'Pair', 'Pack', 'Roll'];

  final List<String> _categorySuggestions = [
    'Smartphones', 'Feature Phones', 'Chargers & Adapters', 'Cables', 
    'Earphones & AirPods', 'Power Banks', 'Cases & Covers', 
    'Tempered Glass', 'Smartwatches', 'Batteries', 'Spare Parts', 'Accessories'
  ];

  final List<String> _brandSuggestions = [
    'Apple', 'Samsung', 'Xiaomi', 'Realme', 'Infinix', 'Tecno', 
    'Vivo', 'Oppo', 'OnePlus', 'Anker', 'Baseus', 'Generic'
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameController = TextEditingController(text: p?.name ?? '');
    _skuController = TextEditingController(text: p?.sku ?? '');
    _barcodeController = TextEditingController(text: p?.barcode ?? '');
    _categoryController = TextEditingController(text: p?.category ?? '');
    _brandController = TextEditingController(text: p?.brand ?? '');
    _quantityController = TextEditingController(text: p != null ? p.currentQuantity.toString() : '0');
    _minStockController = TextEditingController(text: p != null ? p.minStockLevel.toString() : '5');
    _maxStockController = TextEditingController(text: p != null ? p.maxStockLevel.toString() : '100');
    _buyPriceController = TextEditingController(text: p != null ? p.buyingPrice.toStringAsFixed(0) : '');
    _sellPriceController = TextEditingController(text: p != null ? p.sellingPrice.toStringAsFixed(0) : '');
    _descController = TextEditingController(text: p?.description ?? '');
    _selectedUnit = p?.unit ?? 'Pcs';
    _imagePath = p?.imagePath;
    _variants = p != null ? List.from(p.variants) : [];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _skuController.dispose();
    _barcodeController.dispose();
    _categoryController.dispose();
    _brandController.dispose();
    _quantityController.dispose();
    _minStockController.dispose();
    _maxStockController.dispose();
    _buyPriceController.dispose();
    _sellPriceController.dispose();
    _descController.dispose();
    super.dispose();
  }

  void _generateSku() {
    final prefix = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim().substring(0, _nameController.text.trim().length >= 3 ? 3 : _nameController.text.trim().length).toUpperCase()
        : 'SKU';
    final randomPart = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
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
        setState(() {
          _imagePath = files.first.path;
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick image: $e'), backgroundColor: AppColors.danger),
      );
    }
  }

  void _addVariantDialog() {
    final nameCtrl = TextEditingController(text: 'Color');
    final valCtrl = TextEditingController();
    final priceCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add Variant (e.g. Size/Color)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(labelText: 'Variant Type (e.g. Color, Storage, Size)'),
            ),
            SizedBox(height: 12),
            TextField(
              controller: valCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(labelText: 'Variant Value (e.g. Black, 128GB, XL)'),
            ),
            SizedBox(height: 12),
            TextField(
              controller: priceCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(labelText: 'Price Adjustment Rs (+/- Optional)'),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (valCtrl.text.trim().isNotEmpty) {
                setState(() {
                  _variants.add(ProductVariant(
                    name: nameCtrl.text.trim(),
                    value: valCtrl.text.trim(),
                    priceAdjustment: double.tryParse(priceCtrl.text),
                  ));
                });
                Navigator.pop(ctx);
              }
            },
            child: Text('Add Variant'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final buyPrice = double.tryParse(_buyPriceController.text.trim()) ?? 0.0;
      final sellPrice = double.tryParse(_sellPriceController.text.trim()) ?? 0.0;
      final quantity = int.tryParse(_quantityController.text.trim()) ?? 0;
      final minStock = int.tryParse(_minStockController.text.trim()) ?? 5;
      final maxStock = int.tryParse(_maxStockController.text.trim()) ?? 100;

      final updatedProduct = Product(
        id: widget.product?.id,
        name: _nameController.text.trim(),
        sku: _skuController.text.trim().isNotEmpty ? _skuController.text.trim() : null,
        barcode: _barcodeController.text.trim().isNotEmpty ? _barcodeController.text.trim() : null,
        category: _categoryController.text.trim().isNotEmpty ? _categoryController.text.trim() : null,
        brand: _brandController.text.trim().isNotEmpty ? _brandController.text.trim() : null,
        unit: _selectedUnit,
        currentQuantity: quantity,
        minStockLevel: minStock,
        maxStockLevel: maxStock,
        buyingPrice: buyPrice,
        sellingPrice: sellPrice,
        imagePath: _imagePath,
        description: _descController.text.trim().isNotEmpty ? _descController.text.trim() : null,
        createdAt: widget.product?.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
      );

      updatedProduct.variants = _variants;

      if (widget.product == null) {
        await _productRepo.addProduct(updatedProduct);
      } else {
        await _productRepo.updateProduct(updatedProduct);
      }

      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.product == null
                ? '✅ Product "${updatedProduct.name}" created successfully'
                : '✅ Product "${updatedProduct.name}" updated successfully'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('❌ Error saving product: $e'), backgroundColor: AppColors.danger),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.product != null;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 8,
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 750,
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Column(
          children: [
            // Modal Header
            Container(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isEditing ? Icons.edit_note_rounded : Icons.add_circle_outline_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEditing ? 'Edit Product & Inventory' : 'Register New Product',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          isEditing ? 'Update stock quantity, SKU, barcodes, and pricing accurately' : 'Add product with barcodes, cost, selling price and variants',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: Colors.white),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Modal Body Form
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: Form(
                  key: _formKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth > 500;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. General & Image Section
                          _buildSectionHeader('1. BASIC INFORMATION & IMAGE'),
                          SizedBox(height: 12),

                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Product Image Box
                              GestureDetector(
                                onTap: _pickImage,
                                child: Container(
                                  width: 90,
                                  height: 90,
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.cardBorder, width: 1.5),
                                  ),
                                  child: _imagePath != null && File(_imagePath!).existsSync()
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(10),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              Image.file(File(_imagePath!), fit: BoxFit.cover),
                                              Positioned(
                                                bottom: 2,
                                                right: 2,
                                                child: Container(
                                                  padding: EdgeInsets.all(3),
                                                  decoration: BoxDecoration(
                                                    color: Colors.black54,
                                                    shape: BoxShape.circle,
                                                  ),
                                                  child: Icon(Icons.edit, size: 12, color: Colors.white),
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      : Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.add_a_photo_rounded, color: AppColors.primary, size: 28),
                                            SizedBox(height: 4),
                                            Text('Add Image', style: TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.bold)),
                                          ],
                                        ),
                                ),
                              ),
                              SizedBox(width: 14),

                              // Name & Unit
                              Expanded(
                                child: Column(
                                  children: [
                                    TextFormField(
                                      controller: _nameController,
                                      style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                                      decoration: InputDecoration(
                                        labelText: 'Product Name / Title *',
                                        hintText: 'e.g. iPhone 15 Pro Max 256GB',
                                        prefixIcon: Icon(Icons.shopping_bag_rounded, color: AppColors.primary),
                                      ),
                                      validator: (v) => v == null || v.trim().isEmpty ? 'Enter product name' : null,
                                    ),
                                    SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: DropdownButtonFormField<String>(
                                            value: _selectedUnit,
                                            decoration: InputDecoration(
                                              labelText: 'Unit of Measure',
                                              prefixIcon: Icon(Icons.scale_rounded, color: AppColors.primary),
                                            ),
                                            items: _units.map((u) => DropdownMenuItem(value: u, child: Text(u, style: TextStyle(color: AppColors.textPrimary, fontSize: 14)))).toList(),
                                            onChanged: (val) {
                                              if (val != null) setState(() => _selectedUnit = val);
                                            },
                                          ),
                                        ),
                                        if (_imagePath != null) ...[
                                          SizedBox(width: 8),
                                          IconButton(
                                            tooltip: 'Remove Image',
                                            icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                                            onPressed: () => setState(() => _imagePath = null),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: 16),

                          // Category & Brand
                          if (isWide)
                            Row(
                              children: [
                                Expanded(child: _buildCategoryField()),
                                SizedBox(width: 12),
                                Expanded(child: _buildBrandField()),
                              ],
                            )
                          else ...[
                            _buildCategoryField(),
                            SizedBox(height: 10),
                            _buildBrandField(),
                          ],

                          SizedBox(height: 20),

                          // 2. SKU & Barcode Tracking
                          _buildSectionHeader('2. SKU & BARCODE IDENTIFICATION'),
                          SizedBox(height: 12),

                          if (isWide)
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _skuController,
                                    style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                                    decoration: InputDecoration(
                                      labelText: 'SKU Code',
                                      hintText: 'e.g. SKU-APL-15',
                                      prefixIcon: Icon(Icons.tag_rounded, color: AppColors.primary),
                                      suffixIcon: IconButton(
                                        icon: Icon(Icons.autorenew_rounded, color: AppColors.primary),
                                        tooltip: 'Generate SKU',
                                        onPressed: _generateSku,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _barcodeController,
                                    style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                                    decoration: InputDecoration(
                                      labelText: 'Barcode / IMEI / Serial',
                                      hintText: 'e.g. 890123456789',
                                      prefixIcon: Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                                      suffixIcon: IconButton(
                                        icon: Icon(Icons.auto_awesome_rounded, color: AppColors.primary),
                                        tooltip: 'Generate Barcode',
                                        onPressed: _generateBarcode,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            TextFormField(
                              controller: _skuController,
                              style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                              decoration: InputDecoration(
                                labelText: 'SKU Code',
                                hintText: 'e.g. SKU-APL-15',
                                prefixIcon: Icon(Icons.tag_rounded, color: AppColors.primary),
                                suffixIcon: IconButton(
                                  icon: Icon(Icons.autorenew_rounded, color: AppColors.primary),
                                  tooltip: 'Generate SKU',
                                  onPressed: _generateSku,
                                ),
                              ),
                            ),
                            SizedBox(height: 10),
                            TextFormField(
                              controller: _barcodeController,
                              style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                              decoration: InputDecoration(
                                labelText: 'Barcode / IMEI / Serial',
                                hintText: 'e.g. 890123456789',
                                prefixIcon: Icon(Icons.qr_code_scanner_rounded, color: AppColors.primary),
                                suffixIcon: IconButton(
                                  icon: Icon(Icons.auto_awesome_rounded, color: AppColors.primary),
                                  tooltip: 'Generate Barcode',
                                  onPressed: _generateBarcode,
                                ),
                              ),
                            ),
                          ],

                          SizedBox(height: 20),

                          // 3. Stock & Alerts
                          _buildSectionHeader('3. STOCK QUANTITY & ALERT LEVELS'),
                          SizedBox(height: 12),

                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _quantityController,
                                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                                  decoration: InputDecoration(
                                    labelText: 'Current Stock *',
                                    prefixIcon: Icon(Icons.inventory_2_rounded, color: AppColors.primary),
                                  ),
                                  keyboardType: TextInputType.number,
                                  validator: (v) => v == null || int.tryParse(v) == null ? 'Enter number' : null,
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _minStockController,
                                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                                  decoration: InputDecoration(
                                    labelText: 'Min Alert Stock',
                                    prefixIcon: Icon(Icons.warning_amber_rounded, color: AppColors.warning),
                                  ),
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: TextFormField(
                                  controller: _maxStockController,
                                  style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                                  decoration: InputDecoration(
                                    labelText: 'Max Stock Level',
                                    prefixIcon: Icon(Icons.arrow_upward_rounded, color: AppColors.info),
                                  ),
                                  keyboardType: TextInputType.number,
                                ),
                              ),
                            ],
                          ),

                          SizedBox(height: 20),

                          // 4. Pricing & Profit
                          _buildSectionHeader('4. COST PRICE & SALE PRICE (PKR)'),
                          SizedBox(height: 12),

                          if (isWide)
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _buyPriceController,
                                    style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      labelText: 'Cost / Buying Price (Rs) *',
                                      prefixText: 'Rs ',
                                      prefixIcon: Icon(Icons.shopping_cart_checkout_rounded, color: AppColors.textSecondary),
                                    ),
                                    keyboardType: TextInputType.number,
                                    validator: (v) => v == null || double.tryParse(v) == null ? 'Enter valid price' : null,
                                  ),
                                ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _sellPriceController,
                                    style: TextStyle(color: AppColors.primary, fontSize: 14, fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      labelText: 'Selling Price (Rs) *',
                                      prefixText: 'Rs ',
                                      prefixIcon: Icon(Icons.sell_rounded, color: AppColors.primary),
                                    ),
                                    keyboardType: TextInputType.number,
                                    validator: (v) => v == null || double.tryParse(v) == null ? 'Enter valid price' : null,
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            TextFormField(
                              controller: _buyPriceController,
                              style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                labelText: 'Cost / Buying Price (Rs) *',
                                prefixText: 'Rs ',
                                prefixIcon: Icon(Icons.shopping_cart_checkout_rounded, color: AppColors.textSecondary),
                              ),
                              keyboardType: TextInputType.number,
                              validator: (v) => v == null || double.tryParse(v) == null ? 'Enter valid price' : null,
                            ),
                            SizedBox(height: 10),
                            TextFormField(
                              controller: _sellPriceController,
                              style: TextStyle(color: AppColors.primary, fontSize: 14, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                labelText: 'Selling Price (Rs) *',
                                prefixText: 'Rs ',
                                prefixIcon: Icon(Icons.sell_rounded, color: AppColors.primary),
                              ),
                              keyboardType: TextInputType.number,
                              validator: (v) => v == null || double.tryParse(v) == null ? 'Enter valid price' : null,
                            ),
                          ],

                          SizedBox(height: 20),

                          // 5. Variants (Size/Color/Storage)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildSectionHeader('5. VARIANTS (SIZE / COLOR / STORAGE)'),
                              TextButton.icon(
                                onPressed: _addVariantDialog,
                                icon: Icon(Icons.add_rounded, size: 16),
                                label: Text('Add Variant'),
                              ),
                            ],
                          ),
                          SizedBox(height: 8),

                          if (_variants.isEmpty)
                            Container(
                              padding: EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.cardBorder),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.style_outlined, size: 18, color: AppColors.textMuted),
                                  SizedBox(width: 8),
                                  Text(
                                    'No variants added yet (e.g. Size, Color, 128GB/256GB).',
                                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _variants.map((variant) {
                                return Chip(
                                  backgroundColor: AppColors.primaryLight,
                                  label: Text(
                                    '${variant.name}: ${variant.value}${variant.priceAdjustment != null ? " (+Rs ${variant.priceAdjustment!.toStringAsFixed(0)})" : ""}',
                                    style: TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                                  ),
                                  onDeleted: () {
                                    setState(() => _variants.remove(variant));
                                  },
                                );
                              }).toList(),
                            ),

                          SizedBox(height: 20),

                          // 6. Description / Notes
                          _buildSectionHeader('6. SPECIFICATIONS / NOTES'),
                          SizedBox(height: 10),
                          TextFormField(
                            controller: _descController,
                            style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                            decoration: InputDecoration(
                              labelText: 'Notes / Warranty / Specs',
                              hintText: 'Additional details about the product...',
                              prefixIcon: Icon(Icons.notes_rounded, color: AppColors.textSecondary),
                            ),
                            maxLines: 2,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),

            // Modal Footer Actions
            Container(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
                border: Border(top: BorderSide(color: AppColors.cardBorder)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: _isSaving ? null : () => Navigator.pop(context),
                    child: Text('Cancel', style: TextStyle(color: AppColors.textSecondary)),
                  ),
                  SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: _isSaving
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      _isSaving ? 'Saving...' : (isEditing ? 'Save Changes' : 'Create Product'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: AppColors.textSecondary,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _buildCategoryField() {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: _categoryController.text),
      optionsBuilder: (textEditingValue) {
        if (textEditingValue.text.isEmpty) {
          return _categorySuggestions;
        }
        return _categorySuggestions.where((option) {
          return option.toLowerCase().contains(textEditingValue.text.toLowerCase());
        });
      },
      onSelected: (selection) {
        _categoryController.text = selection;
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        controller.addListener(() {
          _categoryController.text = controller.text;
        });
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: 'Category',
            hintText: 'e.g. Smartphones',
            prefixIcon: Icon(Icons.category_rounded, color: AppColors.primary),
          ),
        );
      },
    );
  }

  Widget _buildBrandField() {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: _brandController.text),
      optionsBuilder: (textEditingValue) {
        if (textEditingValue.text.isEmpty) {
          return _brandSuggestions;
        }
        return _brandSuggestions.where((option) {
          return option.toLowerCase().contains(textEditingValue.text.toLowerCase());
        });
      },
      onSelected: (selection) {
        _brandController.text = selection;
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        controller.addListener(() {
          _brandController.text = controller.text;
        });
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          style: TextStyle(color: AppColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: 'Brand',
            hintText: 'e.g. Apple, Samsung',
            prefixIcon: Icon(Icons.business_rounded, color: AppColors.primary),
          ),
        );
      },
    );
  }
}
