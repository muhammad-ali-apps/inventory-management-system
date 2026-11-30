import 'package:flutter/material.dart';
import '../models/investment_model.dart';
import '../models/product_model.dart';
import '../database/investment_repository.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class AddInvestmentScreen extends StatefulWidget {
  const AddInvestmentScreen({super.key});

  @override
  _AddInvestmentScreenState createState() => _AddInvestmentScreenState();
}

class _AddInvestmentScreenState extends State<AddInvestmentScreen> {
  final _formKey = GlobalKey<FormState>();
  final InvestmentRepository _investmentRepo = InvestmentRepository();
  final ProductRepository _productRepo = ProductRepository();

  // Form controllers
  final TextEditingController _descController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  // Variables
  String _selectedType = 'product_purchase';
  Product? _selectedProduct;
  List<Product> _products = [];
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    try {
      List<Product> products = await _productRepo.getAllProducts();
      setState(() {
        _products = products;
      });
    } catch (e) {
      print("Error loading products: $e");
    }
  }

  Future<void> _saveInvestment() async {
    if (_formKey.currentState!.validate()) {
      if (_selectedType == 'product_purchase' && _selectedProduct == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Please select a product for stock purchase'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      setState(() => _isSaving = true);

      try {
        Investment investment = Investment(
          description: _descController.text.trim(),
          amount: double.parse(_amountController.text.trim()),
          type: _selectedType,
          productId: _selectedProduct?.id,
          notes: _notesController.text.trim().isNotEmpty
              ? _notesController.text.trim()
              : null,
        );

        await _investmentRepo.addInvestment(investment);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Expense / capital entry saved.'),
            backgroundColor: AppColors.secondary,
          ),
        );

        Navigator.pop(context);
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not save entry: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      } finally {
        setState(() => _isSaving = false);
      }
    }
  }

  String _getTypeLabel(String type) {
    switch (type) {
      case 'product_purchase':
        return 'Product Stock Purchase';
      case 'expense':
        return 'Operating Expense';
      case 'other':
        return 'General Investment Capital';
      default:
        return type;
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    return ResponsiveScaffold(
      title: 'Add Investment / Expense',
      currentRoute: '/add_investment',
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
                          'Entry Details',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: _selectedType,
                          decoration: InputDecoration(
                            labelText: 'Investment / Expense Type *',
                            prefixIcon: Icon(Icons.category_rounded),
                          ),
                          items: ['product_purchase', 'expense', 'other'].map((
                            type,
                          ) {
                            return DropdownMenuItem(
                              value: type,
                              child: Text(_getTypeLabel(type)),
                            );
                          }).toList(),
                          onChanged: (value) {
                            setState(() {
                              _selectedType = value!;
                            });
                          },
                        ),
                        SizedBox(height: 14),
                        if (_selectedType == 'product_purchase') ...[
                          DropdownButtonFormField<Product>(
                            initialValue: _selectedProduct,
                            decoration: InputDecoration(
                              labelText: 'Target Product in Catalog *',
                              prefixIcon: Icon(Icons.shopping_bag_rounded),
                            ),
                            items: _products.map((product) {
                              return DropdownMenuItem(
                                value: product,
                                child: Text(
                                  '${product.name} (In stock: ${product.currentQuantity})',
                                ),
                              );
                            }).toList(),
                            onChanged: (product) {
                              setState(() {
                                _selectedProduct = product;
                              });
                            },
                            validator: _selectedType == 'product_purchase'
                                ? (value) => value == null
                                      ? 'Please select target product'
                                      : null
                                : null,
                          ),
                          SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _descController,
                          decoration: InputDecoration(
                            labelText: 'Description / Purpose *',
                            hintText:
                                'e.g. Purchased 10 units iPhone 13 from Supplier X',
                            prefixIcon: Icon(Icons.description_rounded),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Please enter description';
                            }
                            return null;
                          },
                        ),
                        SizedBox(height: 14),
                        TextFormField(
                          controller: _amountController,
                          decoration: InputDecoration(
                            labelText: 'Amount Paid / Invested *',
                            prefixText: 'Rs ',
                            prefixIcon: Icon(Icons.payments_rounded),
                          ),
                          keyboardType: TextInputType.number,
                          validator: (value) {
                            if (value == null || value.isEmpty)
                              return 'Please enter amount';
                            final amt = double.tryParse(value);
                            if (amt == null || amt <= 0)
                              return 'Enter a valid amount';
                            return null;
                          },
                        ),
                        SizedBox(height: 14),
                        TextFormField(
                          controller: _notesController,
                          decoration: InputDecoration(
                            labelText: 'Notes / Supplier Reference (Optional)',
                            hintText:
                                'Receipt number, payment channel, vendor name...',
                            prefixIcon: Icon(Icons.note_alt_rounded),
                          ),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 18),

                  Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Entry Date: ${now.day}/${now.month}/${now.year}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Spacer(),
                        Text(
                          'Offline SQLite Protected',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 24),

                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveInvestment,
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
                            ? 'Logging Entry...'
                            : 'SAVE INVESTMENT / EXPENSE',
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
