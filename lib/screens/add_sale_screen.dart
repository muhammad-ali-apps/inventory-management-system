import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../models/sale_model.dart';
import '../database/product_repository.dart';
import '../database/sale_repository.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class AddSaleScreen extends StatefulWidget {
  @override
  _AddSaleScreenState createState() => _AddSaleScreenState();
}

class _AddSaleScreenState extends State<AddSaleScreen> {
  final _formKey = GlobalKey<FormState>();
  final ProductRepository _productRepo = ProductRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Form controllers
  final TextEditingController _quantityController = TextEditingController(text: '1');
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerPhoneController = TextEditingController();
  final TextEditingController _customerAddressController = TextEditingController();
  final TextEditingController _productSearchController = TextEditingController();

  // Variables
  Product? _selectedProduct;
  List<Product> _products = [];
  List<Product> _filteredProducts = [];
  bool _isLoading = false;
  double _unitPrice = 0;
  double _buyingPrice = 0;
  double _totalAmount = 0;
  double _profit = 0;
  double _profitPercentage = 0;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    try {
      List<Product> products = await _productRepo.getAllProducts();
      final availableProducts = products.where((p) => p.currentQuantity > 0).toList();
      setState(() {
        _products = availableProducts;
        _filteredProducts = availableProducts;
        if (availableProducts.isNotEmpty) {
          _selectedProduct = availableProducts.first;
          _unitPrice = availableProducts.first.sellingPrice;
          _buyingPrice = availableProducts.first.buyingPrice;
          _calculateTotals();
        }
      });
    } catch (e) {
      print("Error loading products: $e");
    }
  }

  void _searchProducts(String query) {
    setState(() {
      if (query.isEmpty) {
        _filteredProducts = _products;
      } else {
        _filteredProducts = _products.where((product) {
          return product.name.toLowerCase().contains(query.toLowerCase()) ||
              (product.category?.toLowerCase() ?? '').contains(query.toLowerCase()) ||
              (product.barcode?.toLowerCase() ?? '').contains(query.toLowerCase());
        }).toList();
      }
    });
  }

  void _calculateTotals() {
    if (_selectedProduct != null && _quantityController.text.isNotEmpty) {
      final quantity = int.tryParse(_quantityController.text) ?? 1;
      final unitPrice = _selectedProduct!.sellingPrice;
      final buyingPrice = _selectedProduct!.buyingPrice;

      final totalAmount = unitPrice * quantity;
      final totalCost = buyingPrice * quantity;
      final profit = totalAmount - totalCost;
      final profitPercentage = buyingPrice > 0 ? (profit / totalCost) * 100 : 0;

      setState(() {
        _unitPrice = unitPrice;
        _buyingPrice = buyingPrice;
        _totalAmount = totalAmount;
        _profit = profit;
        _profitPercentage = profitPercentage.toDouble();
      });
    }
  }

  Future<void> _saveSale() async {
    if (_formKey.currentState!.validate()) {
      if (_selectedProduct == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Please select a product first'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      final quantity = int.parse(_quantityController.text);
      if (quantity > _selectedProduct!.currentQuantity) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Insufficient stock. Available: ${_selectedProduct!.currentQuantity}'),
            backgroundColor: AppColors.danger,
          ),
        );
        return;
      }

      setState(() => _isLoading = true);

      try {
        Sale sale = Sale(
          productId: _selectedProduct!.id!,
          productName: _selectedProduct!.name,
          quantity: quantity,
          unitPrice: _unitPrice,
          buyingPrice: _buyingPrice,
          totalAmount: _totalAmount,
          profit: _profit,
          customerName: _customerNameController.text.trim().isNotEmpty
              ? _customerNameController.text.trim()
              : null,
          customerPhone: _customerPhoneController.text.trim().isNotEmpty
              ? _customerPhoneController.text.trim()
              : null,
          customerAddress: _customerAddressController.text.trim().isNotEmpty
              ? _customerAddressController.text.trim()
              : null,
        );

        // Save sale and get new sale ID
        final saleId = await _saleRepo.addSale(sale);
        sale.id = saleId;

        // Update product stock
        final newQuantity = _selectedProduct!.currentQuantity - quantity;
        await _productRepo.updateStock(_selectedProduct!.id!, newQuantity);

        setState(() => _isLoading = false);

        // Show Invoice Success Dialog with instant Print option
        await _showSaleSuccessDialog(sale);
      } catch (e) {
        print("Error saving sale: $e");
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: ${e.toString()}'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _showSaleSuccessDialog(Sale sale) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        final invoiceNum = InvoiceService.getInvoiceNumber(sale);
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          contentPadding: EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.success,
                    size: 40,
                  ),
                ),
              ),
              SizedBox(height: 16),
              Text(
                'Sale Completed!',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Invoice $invoiceNum generated successfully',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Product:', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        Text(sale.productName, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Quantity:', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        Text('${sale.quantity} units', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Customer:', style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                        Text(sale.customerName ?? 'Walk-in Customer', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ],
                    ),
                    Divider(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total Amount Paid:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        Text(
                          'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: 20),

              // Action Buttons: Print Invoice & Done
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(dialogCtx);
                        _invoiceService.openInvoicePreview(context, sale);
                      },
                      icon: Icon(Icons.print_rounded, size: 18),
                      label: Text('Print / View Invoice'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(dialogCtx);
                        Navigator.pop(context); // Return to sales/dashboard
                      },
                      child: Text('Done & Return'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'New Sale (POS Checkout)',
      currentRoute: '/add_sale',
      body: SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 850;

              if (isWide) {
                // Wide Desktop Layout (2 Columns)
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Product Selection & Search
                    Expanded(
                      flex: 5,
                      child: _buildProductPickerCard(),
                    ),
                    SizedBox(width: 20),
                    // Right Column: Quantity, Pricing, Customer Details & Submit
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          _buildSelectedProductCard(),
                          SizedBox(height: 16),
                          _buildCustomerDetailsCard(),
                          SizedBox(height: 16),
                          _buildPricingSummaryCard(),
                          SizedBox(height: 20),
                          _buildSubmitButton(),
                        ],
                      ),
                    ),
                  ],
                );
              }

              // Mobile Layout (Single Column)
              return Column(
                children: [
                  _buildProductPickerCard(),
                  SizedBox(height: 16),
                  _buildSelectedProductCard(),
                  SizedBox(height: 16),
                  _buildCustomerDetailsCard(),
                  SizedBox(height: 16),
                  _buildPricingSummaryCard(),
                  SizedBox(height: 24),
                  _buildSubmitButton(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildProductPickerCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      padding: EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Text(
                '1. Select Product from Inventory',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 14),

          // Search Field
          TextField(
            controller: _productSearchController,
            onChanged: _searchProducts,
            decoration: InputDecoration(
              hintText: 'Search product by name, barcode, model...',
              prefixIcon: Icon(Icons.search_rounded),
              suffixIcon: _productSearchController.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear_rounded),
                      onPressed: () {
                        _productSearchController.clear();
                        _searchProducts('');
                      },
                    )
                  : null,
            ),
          ),

          SizedBox(height: 14),

          // Product List
          Container(
            height: 380,
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.cardBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: _products.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.inventory, size: 40, color: AppColors.textMuted),
                        SizedBox(height: 8),
                        Text(
                          'No products available in stock',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: _filteredProducts.length,
                    separatorBuilder: (context, index) => Divider(color: AppColors.cardBorder, height: 1),
                    itemBuilder: (context, index) {
                      final product = _filteredProducts[index];
                      final isSelected = _selectedProduct?.id == product.id;

                      return ListTile(
                        selected: isSelected,
                        selectedTileColor: AppColors.primaryLight,
                        leading: Container(
                          padding: EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isSelected ? AppColors.primary : AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.phone_android_rounded,
                            color: isSelected ? Colors.white : AppColors.textSecondary,
                            size: 18,
                          ),
                        ),
                        title: Text(
                          product.name,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                            color: isSelected ? AppColors.primary : AppColors.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Stock: ${product.currentQuantity} units • Category: ${product.category ?? "General"}',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                        trailing: Text(
                          'Rs ${product.sellingPrice.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: isSelected ? AppColors.primary : AppColors.textPrimary,
                          ),
                        ),
                        onTap: () {
                          setState(() {
                            _selectedProduct = product;
                            _unitPrice = product.sellingPrice;
                            _buyingPrice = product.buyingPrice;
                            _calculateTotals();
                          });
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedProductCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      padding: EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Text(
                '2. Quantity & Selected Item',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 12),
          if (_selectedProduct != null)
            Container(
              padding: EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedProduct!.name,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.primaryDark),
                        ),
                        Text(
                          'Unit Price: Rs ${_selectedProduct!.sellingPrice.toStringAsFixed(2)} • Available: ${_selectedProduct!.currentQuantity} pcs',
                          style: TextStyle(fontSize: 11, color: AppColors.primary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SizedBox(height: 14),

          // Quantity Field
          TextFormField(
            controller: _quantityController,
            decoration: InputDecoration(
              labelText: 'Quantity to Sell *',
              prefixIcon: Icon(Icons.pin_rounded),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.remove_circle_outline_rounded),
                    onPressed: () {
                      final current = int.tryParse(_quantityController.text) ?? 1;
                      if (current > 1) {
                        _quantityController.text = (current - 1).toString();
                        _calculateTotals();
                      }
                    },
                  ),
                  IconButton(
                    icon: Icon(Icons.add_circle_outline_rounded),
                    onPressed: () {
                      final current = int.tryParse(_quantityController.text) ?? 1;
                      if (_selectedProduct != null && current < _selectedProduct!.currentQuantity) {
                        _quantityController.text = (current + 1).toString();
                        _calculateTotals();
                      }
                    },
                  ),
                ],
              ),
            ),
            keyboardType: TextInputType.number,
            onChanged: (value) => _calculateTotals(),
            validator: (value) {
              if (value == null || value.isEmpty) return 'Enter quantity';
              final qty = int.tryParse(value);
              if (qty == null || qty <= 0) return 'Enter valid quantity';
              if (_selectedProduct != null && qty > _selectedProduct!.currentQuantity) {
                return 'Max available: ${_selectedProduct!.currentQuantity}';
              }
              return null;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerDetailsCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      padding: EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Text(
                '3. Customer & Invoice Info (Optional)',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 14),
          TextFormField(
            controller: _customerNameController,
            decoration: InputDecoration(
              labelText: 'Customer Name',
              hintText: 'e.g. Muhammad Ali (or leave blank for Walk-in)',
              prefixIcon: Icon(Icons.badge_rounded),
            ),
          ),
          SizedBox(height: 12),
          TextFormField(
            controller: _customerPhoneController,
            decoration: InputDecoration(
              labelText: 'Customer Phone / WhatsApp',
              hintText: 'e.g. 0300-1234567',
              prefixIcon: Icon(Icons.phone_rounded),
            ),
            keyboardType: TextInputType.phone,
          ),
          SizedBox(height: 12),
          TextFormField(
            controller: _customerAddressController,
            decoration: InputDecoration(
              labelText: 'Customer City / Address',
              hintText: 'e.g. Commercial Market, Shop 4',
              prefixIcon: Icon(Icons.location_on_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPricingSummaryCard() {
    return Container(
      decoration: BoxDecoration(
        color: Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
      ),
      padding: EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Unit Price:', style: TextStyle(color: Colors.white70, fontSize: 13)),
              Text('Rs ${_unitPrice.toStringAsFixed(2)}', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ],
          ),
          SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Quantity:', style: TextStyle(color: Colors.white70, fontSize: 13)),
              Text('${_quantityController.text} pcs', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ],
          ),
          SizedBox(height: 8),
          Divider(color: Colors.white24, height: 1),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'TOTAL PAYABLE:',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Text(
                'Rs ${_totalAmount.toStringAsFixed(2)}',
                style: TextStyle(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                ),
              ),
            ],
          ),
          SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Profit Margin:', style: TextStyle(color: AppColors.success, fontSize: 11)),
              Text(
                '+Rs ${_profit.toStringAsFixed(2)} (${_profitPercentage.toStringAsFixed(1)}%)',
                style: TextStyle(color: AppColors.success, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: _isLoading ? null : _saveSale,
        icon: _isLoading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
              )
            : Icon(Icons.check_circle_rounded, size: 20),
        label: Text(
          _isLoading ? 'Processing Sale...' : 'COMPLETE SALE & GENERATE INVOICE',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}
