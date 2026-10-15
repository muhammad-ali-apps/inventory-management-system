import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class AddProductScreen extends StatefulWidget {
  @override
  _AddProductScreenState createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _formKey = GlobalKey<FormState>();
  final ProductRepository _productRepo = ProductRepository();

  // Controllers
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _categoryController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController(text: '0');
  final TextEditingController _minStockController = TextEditingController(text: '5');
  final TextEditingController _maxStockController = TextEditingController(text: '100');
  final TextEditingController _buyPriceController = TextEditingController();
  final TextEditingController _sellPriceController = TextEditingController();

  bool _isSaving = false;

  Future<void> _saveProduct() async {
    if (_formKey.currentState!.validate()) {
      setState(() => _isSaving = true);

      try {
        Product product = Product(
          name: _nameController.text.trim(),
          description: _descController.text.trim().isNotEmpty ? _descController.text.trim() : null,
          category: _categoryController.text.trim().isNotEmpty ? _categoryController.text.trim() : null,
          barcode: _barcodeController.text.trim().isNotEmpty ? _barcodeController.text.trim() : null,
          currentQuantity: int.tryParse(_quantityController.text) ?? 0,
          minStockLevel: int.tryParse(_minStockController.text) ?? 5,
          maxStockLevel: int.tryParse(_maxStockController.text) ?? 100,
          buyingPrice: double.tryParse(_buyPriceController.text) ?? 0,
          sellingPrice: double.tryParse(_sellPriceController.text) ?? 0,
        );

        await _productRepo.addProduct(product);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✅ Product "${product.name}" registered successfully'),
            backgroundColor: AppColors.secondary,
          ),
        );

        Navigator.pop(context);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('❌ Error: $e'),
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
                  // Product Info Card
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
                          'General Information',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        SizedBox(height: 16),
                        TextFormField(
                          controller: _nameController,
                          decoration: InputDecoration(
                            labelText: 'Product Name / Model *',
                            hintText: 'e.g. Samsung Galaxy A55 128GB',
                            prefixIcon: Icon(Icons.phone_android_rounded),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter product name';
                            }
                            return null;
                          },
                        ),
                        SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _categoryController,
                                decoration: InputDecoration(
                                  labelText: 'Category',
                                  hintText: 'e.g. Mobile, Charger, Battery',
                                  prefixIcon: Icon(Icons.category_rounded),
                                ),
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _barcodeController,
                                decoration: InputDecoration(
                                  labelText: 'Barcode / IMEI / Serial',
                                  hintText: 'e.g. 89201928190',
                                  prefixIcon: Icon(Icons.qr_code_rounded),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 14),
                        TextFormField(
                          controller: _descController,
                          decoration: InputDecoration(
                            labelText: 'Product Description / Specs (Optional)',
                            hintText: 'Color, warranty status, variant details...',
                            prefixIcon: Icon(Icons.notes_rounded),
                          ),
                          maxLines: 2,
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
                          'Inventory Stock & Thresholds',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _quantityController,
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

                  // Pricing & Profit Card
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
                          'Pricing & Margins (Rs)',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _buyPriceController,
                                decoration: InputDecoration(
                                  labelText: 'Cost / Buying Price *',
                                  prefixText: 'Rs ',
                                  prefixIcon: Icon(Icons.shopping_cart_rounded),
                                ),
                                keyboardType: TextInputType.number,
                                validator: (value) {
                                  if (value == null || value.isEmpty) return 'Enter buying price';
                                  if (double.tryParse(value) == null) return 'Enter valid number';
                                  return null;
                                },
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: TextFormField(
                                controller: _sellPriceController,
                                decoration: InputDecoration(
                                  labelText: 'Selling Price *',
                                  prefixText: 'Rs ',
                                  prefixIcon: Icon(Icons.sell_rounded),
                                ),
                                keyboardType: TextInputType.number,
                                validator: (value) {
                                  if (value == null || value.isEmpty) return 'Enter selling price';
                                  if (double.tryParse(value) == null) return 'Enter valid number';
                                  return null;
                                },
                              ),
                            ),
                          ],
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
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Icon(Icons.check_circle_rounded),
                      label: Text(
                        _isSaving ? 'Saving Product...' : 'SAVE PRODUCT TO INVENTORY',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
