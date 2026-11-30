import 'dart:io';
import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../models/sale_model.dart';
import '../models/cart_item_model.dart';
import '../models/customer_model.dart';
import '../database/product_repository.dart';
import '../database/sale_repository.dart';
import '../database/customer_repository.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  _PosScreenState createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final ProductRepository _productRepo = ProductRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final CustomerRepository _customerRepo = CustomerRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Search & Barcode
  final TextEditingController _barcodeScanController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();

  // Cart
  final List<CartItem> _cart = [];
  double _discount = 0.0;
  double _taxPercent = 0.0;
  String _paymentMethod = 'Cash'; // Cash, Bank, Card, Udhaar, Partial
  double _paidAmount = 0.0;

  // Customers
  List<Customer> _customers = [];
  Customer? _selectedCustomer;

  // Products
  List<Product> _allProducts = [];
  List<Product> _filteredProducts = [];
  List<String> _categories = [];
  String _selectedCategory = 'All';

  bool _isLoading = true;
  bool _isProcessingSale = false;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _barcodeScanController.dispose();
    _searchController.dispose();
    _barcodeFocus.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoading = true);
    try {
      final products = await _productRepo.getAllProducts();
      final customers = await _customerRepo.getAllCustomers();
      final categories = await _productRepo.getCategories();

      setState(() {
        _allProducts = products;
        _filteredProducts = products
            .where((p) => p.currentQuantity > 0)
            .toList();
        _customers = customers;
        _categories = categories;
        _isLoading = false;
      });

      // Request focus for barcode scanner
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _barcodeFocus.requestFocus();
      });
    } catch (e) {
      print("Error loading POS data: $e");
      setState(() => _isLoading = false);
    }
  }

  void _onBarcodeSubmitted(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return;

    final product = await _productRepo.getProductByBarcodeOrSku(code);
    _barcodeScanController.clear();
    _barcodeFocus.requestFocus();

    if (product != null) {
      if (product.currentQuantity <= 0) {
        _showToast('Item "${product.name}" is OUT OF STOCK!', isError: true);
        return;
      }
      _addToCart(product);
    } else {
      _showToast('No product found with barcode / SKU "$code"', isError: true);
    }
  }

  void _onSearchChanged(String query) {
    setState(() {
      _filteredProducts = _allProducts.where((p) {
        final matchesSearch =
            query.isEmpty ||
            p.name.toLowerCase().contains(query.toLowerCase()) ||
            (p.barcode?.toLowerCase() ?? '').contains(query.toLowerCase()) ||
            (p.sku?.toLowerCase() ?? '').contains(query.toLowerCase()) ||
            (p.brand?.toLowerCase() ?? '').contains(query.toLowerCase());
        final matchesCat =
            _selectedCategory == 'All' || p.category == _selectedCategory;
        return matchesSearch && matchesCat && p.currentQuantity > 0;
      }).toList();
    });
  }

  void _filterCategory(String cat) {
    setState(() {
      _selectedCategory = cat;
      _onSearchChanged(_searchController.text);
    });
  }

  void _addToCart(Product product) {
    setState(() {
      final existingIndex = _cart.indexWhere(
        (item) => item.productId == product.id,
      );
      if (existingIndex >= 0) {
        if (_cart[existingIndex].quantity < product.currentQuantity) {
          _cart[existingIndex].quantity++;
          _showToast(
            'Increased "${product.name}" quantity to ${_cart[existingIndex].quantity}',
          );
        } else {
          _showToast(
            'Cannot add more. Stock limit: ${product.currentQuantity}',
            isError: true,
          );
        }
      } else {
        _cart.add(
          CartItem(
            productId: product.id!,
            productName: product.name,
            sku: product.sku,
            barcode: product.barcode,
            unitPrice: product.sellingPrice,
            buyingPrice: product.buyingPrice,
            unit: product.unit,
            quantity: 1,
            maxStock: product.currentQuantity,
          ),
        );
        _showToast('Added "${product.name}" to cart');
      }
      _paidAmount = _calculateNetTotal();
    });
  }

  void _incrementCartItem(int index) {
    setState(() {
      final item = _cart[index];
      final prod = _allProducts.firstWhere(
        (p) => p.id == item.productId,
        orElse: () => Product(
          name: '',
          currentQuantity: item.maxStock,
          buyingPrice: 0,
          sellingPrice: 0,
        ),
      );
      if (item.quantity < prod.currentQuantity) {
        item.quantity++;
        _paidAmount = _calculateNetTotal();
      } else {
        _showToast(
          'Stock limit reached (${prod.currentQuantity} ${item.unit})',
          isError: true,
        );
      }
    });
  }

  void _decrementCartItem(int index) {
    setState(() {
      if (_cart[index].quantity > 1) {
        _cart[index].quantity--;
      } else {
        _cart.removeAt(index);
      }
      _paidAmount = _calculateNetTotal();
    });
  }

  void _removeCartItem(int index) {
    setState(() {
      _cart.removeAt(index);
      _paidAmount = _calculateNetTotal();
    });
  }

  void _clearCart() {
    setState(() {
      _cart.clear();
      _discount = 0.0;
      _taxPercent = 0.0;
      _paidAmount = 0.0;
      _selectedCustomer = null;
    });
  }

  double _calculateSubtotal() {
    return _cart.fold<double>(0.0, (sum, item) => sum + item.subtotal);
  }

  double _calculateTax() {
    final sub = _calculateSubtotal() - _discount;
    if (sub <= 0 || _taxPercent <= 0) return 0.0;
    return (sub * _taxPercent) / 100;
  }

  double _calculateNetTotal() {
    final sub = _calculateSubtotal();
    final net = (sub - _discount) + _calculateTax();
    return net > 0 ? net : 0.0;
  }

  double _calculateProfit() {
    return _cart.fold<double>(0.0, (sum, item) => sum + item.profit) -
        _discount;
  }

  void _showToast(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.danger : AppColors.secondary,
        duration: Duration(milliseconds: 1400),
      ),
    );
  }

  void _openAddNewCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Register New Customer',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Customer Name *',
                prefixIcon: Icon(Icons.person_rounded),
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Phone / WhatsApp',
                prefixIcon: Icon(Icons.phone_rounded),
              ),
              keyboardType: TextInputType.phone,
            ),
            SizedBox(height: 12),
            TextField(
              controller: addrCtrl,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Address / Area',
                prefixIcon: Icon(Icons.location_on_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isNotEmpty) {
                final customer = Customer(
                  name: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim().isNotEmpty
                      ? phoneCtrl.text.trim()
                      : null,
                  address: addrCtrl.text.trim().isNotEmpty
                      ? addrCtrl.text.trim()
                      : null,
                );
                final id = await _customerRepo.addCustomer(customer);
                customer.id = id;
                final allCust = await _customerRepo.getAllCustomers();
                setState(() {
                  _customers = allCust;
                  _selectedCustomer = customer;
                });
                Navigator.pop(ctx);
                _showToast('Customer "${customer.name}" registered!');
              }
            },
            child: Text('Save Customer'),
          ),
        ],
      ),
    );
  }

  Future<void> _processCheckout() async {
    if (_cart.isEmpty) {
      _showToast('Cart is empty. Add products to checkout.', isError: true);
      return;
    }

    final netTotal = _calculateNetTotal();
    final subtotal = _calculateSubtotal();
    final tax = _calculateTax();
    final profit = _calculateProfit();

    double paid = _paidAmount;
    if (_paymentMethod == 'Cash' ||
        _paymentMethod == 'Bank' ||
        _paymentMethod == 'Card') {
      paid = netTotal;
    } else if (_paymentMethod == 'Udhaar') {
      paid = 0.0;
    }

    final due = (netTotal - paid) > 0 ? (netTotal - paid) : 0.0;

    if (due > 0 && _selectedCustomer == null) {
      _showToast(
        'Please select or add a Customer for Udhaar / Partial balance!',
        isError: true,
      );
      return;
    }

    String paymentStatus = 'Paid';
    if (due >= netTotal) {
      paymentStatus = 'Udhaar';
    } else if (due > 0) {
      paymentStatus = 'Partial';
    }

    setState(() => _isProcessingSale = true);

    try {
      final invoiceNumber =
          'INV-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';

      final sale = Sale(
        invoiceNo: invoiceNumber,
        customerId: _selectedCustomer?.id,
        productId: _cart.first.productId,
        productName: _cart.length == 1
            ? _cart.first.productName
            : '${_cart.first.productName} +${_cart.length - 1} items',
        quantity: _cart.fold<int>(0, (sum, i) => sum + i.quantity),
        unitPrice: _cart.first.unitPrice,
        buyingPrice: _cart.first.buyingPrice,
        subtotal: subtotal,
        discount: _discount,
        tax: tax,
        totalAmount: netTotal,
        paidAmount: paid,
        dueAmount: due,
        profit: profit,
        paymentMethod: _paymentMethod,
        paymentStatus: paymentStatus,
        customerName: _selectedCustomer?.name ?? 'Walk-in Customer',
        customerPhone: _selectedCustomer?.phone,
        customerAddress: _selectedCustomer?.address,
      );

      sale.cartItems = _cart;

      final saleId = await _saleRepo.addSale(sale);
      sale.id = saleId;

      _showCheckoutSuccessDialog(sale);
      _clearCart();
      _loadInitialData(); // Reload stocks
    } catch (e) {
      _showToast('Error processing sale: $e', isError: true);
    } finally {
      setState(() => _isProcessingSale = false);
    }
  }

  void _showCheckoutSuccessDialog(Sale sale) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          contentPadding: EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.success,
                  size: 40,
                ),
              ),
              SizedBox(height: 14),
              Text(
                'Sale Completed!',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                'Invoice ${sale.invoiceNo} successfully generated',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              SizedBox(height: 14),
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
                        Text(
                          'Customer:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          sale.customerName ?? 'Walk-in Customer',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Items / Units:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          '${sale.quantity} Unit(s)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Net Total:',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          'Rs ${sale.totalAmount.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    if (sale.dueAmount > 0) ...[
                      SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Due (Udhaar):',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.danger,
                            ),
                          ),
                          Text(
                            'Rs ${sale.dueAmount.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _invoiceService.openInvoicePreview(context, sale);
                      },
                      icon: Icon(Icons.print_rounded, size: 18),
                      label: Text('Print Receipt'),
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
                      onPressed: () => Navigator.pop(ctx),
                      child: Text('Done / New Sale'),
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
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 1000;

    return ResponsiveScaffold(
      title: 'POS - Point of Sale Counter',
      currentRoute: '/add_sale',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh Products',
          onPressed: _loadInitialData,
        ),
        SizedBox(width: 8),
      ],
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : isDesktop
          ? Row(
              children: [
                // Left 60%: Product Catalog & Search
                Expanded(flex: 6, child: _buildProductsPanel()),
                VerticalDivider(width: 1, color: AppColors.cardBorder),
                // Right 40%: Active Cart & Checkout
                Expanded(flex: 4, child: _buildCartPanel()),
              ],
            )
          : Column(
              children: [
                // Compact cart header for mobile
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  color: AppColors.primaryLight,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Cart: ${_cart.length} item(s) • Rs ${_calculateNetTotal().toStringAsFixed(0)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => _showMobileCartBottomSheet(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                        ),
                        child: Text(
                          'View Cart / Checkout',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _buildProductsPanel()),
              ],
            ),
    );
  }

  Widget _buildProductsPanel() {
    return Column(
      children: [
        // Barcode & Quick Search Header
        Container(
          padding: EdgeInsets.all(14),
          color: Colors.white,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: TextField(
                      controller: _barcodeScanController,
                      focusNode: _barcodeFocus,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Scan Barcode / Enter SKU (Press Enter)',
                        hintText: 'Autofocused for hardware barcode scanner...',
                        prefixIcon: Icon(
                          Icons.qr_code_scanner_rounded,
                          color: AppColors.primary,
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      onSubmitted: _onBarcodeSubmitted,
                    ),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    flex: 6,
                    child: TextField(
                      controller: _searchController,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Search Products',
                        hintText: 'Search by name, model or brand...',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: AppColors.textSecondary,
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      onChanged: _onSearchChanged,
                    ),
                  ),
                ],
              ),
              if (_categories.isNotEmpty) ...[
                SizedBox(height: 10),
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _buildCategoryChip('All'),
                      ..._categories.map((c) => _buildCategoryChip(c)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        Divider(height: 1, color: AppColors.cardBorder),

        // Products Grid
        Expanded(
          child: _filteredProducts.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.inventory_2_outlined,
                        size: 50,
                        color: AppColors.textMuted,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'No matching in-stock products',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  padding: EdgeInsets.all(12),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: 180,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: _filteredProducts.length,
                  itemBuilder: (context, idx) =>
                      _buildProductCard(_filteredProducts[idx]),
                ),
        ),
      ],
    );
  }

  Widget _buildCategoryChip(String cat) {
    final isSelected = _selectedCategory == cat;
    return Padding(
      padding: EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(
          cat,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? Colors.white : AppColors.textPrimary,
          ),
        ),
        selected: isSelected,
        selectedColor: AppColors.primary,
        backgroundColor: AppColors.surfaceSubtle,
        showCheckmark: false,
        onSelected: (_) => _filterCategory(cat),
      ),
    );
  }

  Widget _buildProductCard(Product product) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: InkWell(
        onTap: () => _addToCart(product),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.successLight,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${product.currentQuantity} ${product.unit}',
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: AppColors.success,
                      ),
                    ),
                  ),
                  if (product.brand != null && product.brand!.isNotEmpty)
                    Text(
                      product.brand!,
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
              SizedBox(height: 6),
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child:
                          product.imagePath != null &&
                              File(product.imagePath!).existsSync()
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(product.imagePath!),
                                fit: BoxFit.cover,
                              ),
                            )
                          : Center(
                              child: Text(
                                product.name.isNotEmpty
                                    ? product.name[0].toUpperCase()
                                    : 'P',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        product.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Rs ${product.sellingPrice.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: AppColors.primary,
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.add, size: 14, color: Colors.white),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCartPanel() {
    final subtotal = _calculateSubtotal();
    final tax = _calculateTax();
    final netTotal = _calculateNetTotal();
    final due = (_calculateNetTotal() - _paidAmount) > 0
        ? (_calculateNetTotal() - _paidAmount)
        : 0.0;

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          // Customer Selection Header
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: AppColors.surfaceSubtle,
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<Customer?>(
                      value: _selectedCustomer,
                      isDense: true,
                      isExpanded: true,
                      hint: Row(
                        children: [
                          Icon(
                            Icons.person_outline_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Walk-in Customer (Select or Add)',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      items: [
                        DropdownMenuItem<Customer?>(
                          value: null,
                          child: Text(
                            'Walk-in Customer (Cash)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        ..._customers.map(
                          (c) => DropdownMenuItem<Customer?>(
                            value: c,
                            child: Text(
                              '${c.name} ${c.outstandingBalance > 0 ? "(Udhaar: Rs ${c.outstandingBalance.toStringAsFixed(0)})" : ""}',
                              style: TextStyle(
                                fontSize: 12,
                                color: c.outstandingBalance > 0
                                    ? AppColors.danger
                                    : AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (val) {
                        setState(() => _selectedCustomer = val);
                      },
                    ),
                  ),
                ),
                SizedBox(width: 8),
                IconButton(
                  icon: Icon(
                    Icons.person_add_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  tooltip: 'Register New Customer',
                  onPressed: _openAddNewCustomerDialog,
                ),
              ],
            ),
          ),

          Divider(height: 1, color: AppColors.cardBorder),

          // Cart Items List
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.shopping_cart_outlined,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'POS Cart is Empty',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          'Click items on the left or scan barcode',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.all(12),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 12, color: AppColors.cardBorder),
                    itemBuilder: (context, idx) {
                      final item = _cart[idx];
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.productName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.textPrimary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Rs ${item.unitPrice.toStringAsFixed(0)} / ${item.unit}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Quantity Increment / Decrement
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.remove_circle_outline_rounded,
                                  size: 18,
                                  color: AppColors.textSecondary,
                                ),
                                padding: EdgeInsets.zero,
                                constraints: BoxConstraints(),
                                onPressed: () => _decrementCartItem(idx),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: Text(
                                  '${item.quantity}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.add_circle_outline_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                padding: EdgeInsets.zero,
                                constraints: BoxConstraints(),
                                onPressed: () => _incrementCartItem(idx),
                              ),
                            ],
                          ),
                          SizedBox(width: 12),
                          Text(
                            'Rs ${item.subtotal.toStringAsFixed(0)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: AppColors.danger,
                            ),
                            padding: EdgeInsets.only(left: 6),
                            constraints: BoxConstraints(),
                            onPressed: () => _removeCartItem(idx),
                          ),
                        ],
                      );
                    },
                  ),
          ),

          Divider(height: 1, color: AppColors.cardBorder),

          // Bill Summary & Checkout Form
          Container(
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.surfaceSubtle),
            child: Column(
              children: [
                // Discounts & Taxes Row
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Discount (Rs)',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        keyboardType: TextInputType.number,
                        onChanged: (val) {
                          setState(() {
                            _discount = double.tryParse(val) ?? 0.0;
                            _paidAmount = _calculateNetTotal();
                          });
                        },
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Tax / GST (%)',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        keyboardType: TextInputType.number,
                        onChanged: (val) {
                          setState(() {
                            _taxPercent = double.tryParse(val) ?? 0.0;
                            _paidAmount = _calculateNetTotal();
                          });
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),

                // Payment Method Selector
                Row(
                  children: [
                    Text(
                      'Payment: ',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(width: 4),
                    Expanded(
                      child: Wrap(
                        spacing: 4,
                        children: ['Cash', 'Bank', 'Udhaar', 'Partial'].map((
                          method,
                        ) {
                          final isSel = _paymentMethod == method;
                          return ChoiceChip(
                            label: Text(
                              method,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: isSel
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: isSel
                                    ? Colors.white
                                    : AppColors.textPrimary,
                              ),
                            ),
                            selected: isSel,
                            selectedColor: AppColors.primary,
                            padding: EdgeInsets.zero,
                            onSelected: (_) {
                              setState(() {
                                _paymentMethod = method;
                                if (method == 'Cash' || method == 'Bank') {
                                  _paidAmount = _calculateNetTotal();
                                } else if (method == 'Udhaar') {
                                  _paidAmount = 0.0;
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),

                if (_paymentMethod == 'Partial') ...[
                  SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.success,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Cash Paid Now (Rs)',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          keyboardType: TextInputType.number,
                          onChanged: (val) {
                            setState(() {
                              _paidAmount = double.tryParse(val) ?? 0.0;
                            });
                          },
                        ),
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Due: Rs ${due.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.danger,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],

                SizedBox(height: 10),
                Divider(height: 1, color: AppColors.cardBorder),
                SizedBox(height: 8),

                // Subtotal & Grand Total Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Subtotal: Rs ${subtotal.toStringAsFixed(0)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      'TOTAL: Rs ${netTotal.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),

                SizedBox(height: 12),

                // Action Buttons: Clear & Checkout
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: _cart.isEmpty ? null : _clearCart,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      child: Icon(
                        Icons.delete_sweep_rounded,
                        color: AppColors.danger,
                        size: 20,
                      ),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isProcessingSale ? null : _processCheckout,
                        icon: _isProcessingSale
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(Icons.check_circle_rounded, size: 20),
                        label: Text(
                          _isProcessingSale
                              ? 'PROCESSING...'
                              : 'CHARGE & PRINT RECEIPT',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showMobileCartBottomSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) =>
          FractionallySizedBox(heightFactor: 0.85, child: _buildCartPanel()),
    );
  }
}
