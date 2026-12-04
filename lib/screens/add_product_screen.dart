import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class AddProductScreen extends StatefulWidget {
  const AddProductScreen({super.key});

  @override
  _AddProductScreenState createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _formKey = GlobalKey<FormState>();
  final ProductRepository _productRepo = ProductRepository();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _skuController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _categoryController = TextEditingController();
  final TextEditingController _brandController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController(
    text: '0',
  );
  final TextEditingController _minStockController = TextEditingController(
    text: '5',
  );
  final TextEditingController _maxStockController = TextEditingController(
    text: '100',
  );
  final TextEditingController _buyPriceController = TextEditingController();
  final TextEditingController _sellPriceController = TextEditingController();
  final TextEditingController _descController = TextEditingController();

  String _selectedUnit = 'Pcs';
  String? _imagePath;
  final List<ProductVariant> _variants = [];
  bool _isSaving = false;

  final List<String> _units = [
    'Pcs',
    'Box',
    'Kg',
    'Meter',
    'Set',
    'Pair',
    'Pack',
    'Roll',
  ];

  void _generateSku() {
    final prefix = _nameController.text.trim().isNotEmpty
        ? _nameController.text
              .trim()
              .substring(
                0,
                _nameController.text.trim().length >= 3
                    ? 3
                    : _nameController.text.trim().length,
              )
              .toUpperCase()
        : 'SKU';
    final random = DateTime.now().millisecondsSinceEpoch.toString().substring(
      7,
    );
    setState(() => _skuController.text = '$prefix-$random');
  }

  void _generateBarcode() {
    final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
    setState(
      () =>
          _barcodeController.text = timestamp.substring(timestamp.length - 12),
    );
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
    } catch (_) {}
  }

  void _addVariantDialog() {
    final nameCtrl = TextEditingController(text: 'Color');
    final valCtrl = TextEditingController();
    final priceCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Add Variant (e.g. Size/Color)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                labelText: 'Variant Type (e.g. Color, Storage, Size)',
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: valCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                labelText: 'Variant Value (e.g. Black, 128GB, XL)',
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: priceCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                labelText: 'Price Adjustment Rs (+/- Optional)',
              ),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              if (valCtrl.text.trim().isNotEmpty) {
                setState(() {
                  _variants.add(
                    ProductVariant(
                      name: nameCtrl.text.trim(),
                      value: valCtrl.text.trim(),
                      priceAdjustment: double.tryParse(priceCtrl.text),
                    ),
                  );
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

  Future<void> _saveProduct() async {
    if (_formKey.currentState!.validate()) {
      setState(() => _isSaving = true);
      try {
        final product = Product(
          name: _nameController.text.trim(),
          sku: _skuController.text.trim().isNotEmpty
              ? _skuController.text.trim()
              : null,
          barcode: _barcodeController.text.trim().isNotEmpty
              ? _barcodeController.text.trim()
              : null,
          category: _categoryController.text.trim().isNotEmpty
              ? _categoryController.text.trim()
              : null,
          brand: _brandController.text.trim().isNotEmpty
              ? _brandController.text.trim()
              : null,
          unit: _selectedUnit,
          currentQuantity: int.tryParse(_quantityController.text) ?? 0,
          minStockLevel: int.tryParse(_minStockController.text) ?? 5,
          maxStockLevel: int.tryParse(_maxStockController.text) ?? 100,
          buyingPrice: double.tryParse(_buyPriceController.text) ?? 0,
          sellingPrice: double.tryParse(_sellPriceController.text) ?? 0,
          imagePath: _imagePath,
          description: _descController.text.trim().isNotEmpty
              ? _descController.text.trim()
              : null,
        );
        product.variants = _variants;

        await _productRepo.addProduct(product);

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Product "${product.name}" saved.',
            ),
            backgroundColor: AppColors.success,
          ),
        );

        Navigator.pop(context);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving product: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      } finally {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Add New Product',
      currentRoute: '/add_product',
      body: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 800),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // General Info Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '1. General Information & Image',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GestureDetector(
                              onTap: _pickImage,
                              child: Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: AppColors.cardBorder,
                                  ),
                                ),
                                child:
                                    _imagePath != null &&
                                        File(_imagePath!).existsSync()
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.file(
                                          File(_imagePath!),
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    : Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.add_photo_alternate_rounded,
                                            color: AppColors.primary,
                                          ),
                                          Text(
                                            'Photo (Optional)',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              color: AppColors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                children: [
                                  TextFormField(
                                    controller: _nameController,
                                    style: TextStyle(
                                      color: AppColors.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: 'Product Name / Model *',
                                      hintText: 'e.g. Samsung Galaxy A55 128GB',
                                      prefixIcon: Icon(
                                        Icons.phone_android_rounded,
                                      ),
                                    ),
                                    validator: (v) =>
                                        v == null || v.trim().isEmpty
                                        ? 'Enter product name'
                                        : null,
                                  ),
                                  SizedBox(height: 10),
                                  DropdownButtonFormField<String>(
                                    initialValue: _selectedUnit,
                                    decoration: InputDecoration(
                                      labelText: 'Unit of Measure',
                                      prefixIcon: Icon(Icons.scale_rounded),
                                    ),
                                    items: _units
                                        .map(
                                          (u) => DropdownMenuItem(
                                            value: u,
                                            child: Text(
                                              u,
                                              style: TextStyle(
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (val) {
                                      if (val != null)
                                        setState(() => _selectedUnit = val);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _categoryController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Category',
                                  hintText: 'e.g. Smartphones, Accessories',
                                  prefixIcon: Icon(Icons.category_rounded),
                                ),
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _brandController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Brand / Manufacturer',
                                  hintText: 'e.g. Apple, Samsung, Anker',
                                  prefixIcon: Icon(Icons.business_rounded),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  // SKU & Barcode Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '2. Barcode & SKU Identification',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _skuController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'SKU Code',
                                  hintText: 'e.g. SKU-SAM-001',
                                  prefixIcon: Icon(Icons.tag_rounded),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      Icons.autorenew_rounded,
                                      color: AppColors.primary,
                                    ),
                                    tooltip: 'Auto Generate SKU',
                                    onPressed: _generateSku,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _barcodeController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Barcode / IMEI / Serial',
                                  hintText: 'e.g. 89201928190',
                                  prefixIcon: Icon(
                                    Icons.qr_code_scanner_rounded,
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      Icons.qr_code_2_rounded,
                                      color: AppColors.primary,
                                    ),
                                    tooltip: 'Generate Barcode',
                                    onPressed: _generateBarcode,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  // Stock & Thresholds Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '3. Inventory Stock & Thresholds',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _quantityController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Initial Quantity *',
                                  prefixIcon: Icon(Icons.inventory_2_rounded),
                                ),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _minStockController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Min Alert Level *',
                                  prefixIcon: Icon(Icons.warning_amber_rounded),
                                ),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _maxStockController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Max Stock Level *',
                                  prefixIcon: Icon(Icons.upgrade_rounded),
                                ),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  // Pricing & Margins Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '4. Cost & Selling Price (Rs)',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _buyPriceController,
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Cost / Buying Price *',
                                  prefixText: 'Rs ',
                                  prefixIcon: Icon(Icons.shopping_cart_rounded),
                                ),
                                keyboardType: TextInputType.number,
                                validator: (v) =>
                                    v == null || double.tryParse(v) == null
                                    ? 'Enter buying price'
                                    : null,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _sellPriceController,
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                                decoration: InputDecoration(
                                  labelText: 'Selling Price *',
                                  prefixText: 'Rs ',
                                  prefixIcon: Icon(Icons.sell_rounded),
                                ),
                                keyboardType: TextInputType.number,
                                validator: (v) =>
                                    v == null || double.tryParse(v) == null
                                    ? 'Enter selling price'
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  // Variants Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '5. Variants (Color, Size, Specs)',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _addVariantDialog,
                              icon: Icon(Icons.add_rounded),
                              label: Text('Add Variant'),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        if (_variants.isEmpty)
                          Text(
                            'No variants added. Click "Add Variant" to add color, storage or size options.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          )
                        else
                          Wrap(
                            spacing: 8,
                            children: _variants
                                .map(
                                  (v) => Chip(
                                    label: Text('${v.name}: ${v.value}'),
                                    onDeleted: () =>
                                        setState(() => _variants.remove(v)),
                                  ),
                                )
                                .toList(),
                          ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  // Specs Card
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '6. Specifications & Notes',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 12),
                        TextFormField(
                          controller: _descController,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Product Description / Notes (Optional)',
                            hintText:
                                'Warranty status, condition, serial notes...',
                            prefixIcon: Icon(Icons.notes_rounded),
                          ),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 24),

                  // Save Button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveProduct,
                      icon: _isSaving
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(Icons.check_circle_rounded),
                      label: Text(
                        _isSaving
                            ? 'Saving Product...'
                            : 'SAVE PRODUCT TO INVENTORY',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
