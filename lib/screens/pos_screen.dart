import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/customer_repository.dart';
import '../database/product_repository.dart';
import '../database/sale_repository.dart';
import '../models/cart_item_model.dart';
import '../models/compatibility_models.dart';
import '../models/customer_model.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../models/sale_model.dart';
import '../services/invoice_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/responsive_scaffold.dart';

enum _DiscountMode { fixed, percent }

class _HeldSale {
  final String id;
  final DateTime heldAt;
  final List<CartItem> items;
  final Customer? customer;
  final double discountInput;
  final _DiscountMode discountMode;
  final double taxPercent;
  final String paymentMethod;
  final double partialPaidAmount;

  const _HeldSale({
    required this.id,
    required this.heldAt,
    required this.items,
    required this.customer,
    required this.discountInput,
    required this.discountMode,
    required this.taxPercent,
    required this.paymentMethod,
    required this.partialPaidAmount,
  });

  double get subtotal => items.fold<double>(0.0, (sum, i) => sum + i.subtotal);
  int get totalUnits => items.fold<int>(0, (sum, i) => sum + i.quantity);
}

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  _PosScreenState createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen>
    with AppShellTabRefreshMixin<PosScreen> {
  @override
  String get shellTabRoute => '/add_sale';

  @override
  void onShellTabRefreshed() => _loadInitialData(
    showFullLoader: false,
    requestScannerFocus: false,
  );
  final ProductRepository _productRepo = ProductRepository();
  final CompatibilityRepository _compatRepo = CompatibilityRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final CustomerRepository _customerRepo = CustomerRepository();
  final InvoiceService _invoiceService = InvoiceService();

  // Search, Barcode & Checkout Input Controllers
  final TextEditingController _barcodeScanController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _discountController = TextEditingController();
  final TextEditingController _taxController = TextEditingController();
  final TextEditingController _paidAmountController = TextEditingController();

  final FocusNode _barcodeFocus = FocusNode();
  final FocusNode _searchFocus = FocusNode();

  static final List<TextInputFormatter> _decimalInputFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  // Cart & Billing State
  final List<CartItem> _cart = [];
  final List<_HeldSale> _heldSales = [];
  double _discountInput = 0.0;
  _DiscountMode _discountMode = _DiscountMode.fixed;
  double _taxPercent = 0.0;
  String _paymentMethod = 'Cash'; // Cash, Bank, Udhaar, Partial
  double _partialPaidAmount = 0.0;

  // Customers
  List<Customer> _customers = [];
  Customer? _selectedCustomer;

  // Products & Configured Categories
  List<Product> _allProducts = [];
  List<Product> _filteredProducts = [];
  List<AccessoryCategory> _managedCategories = [];
  Map<int, List<SellableProductVariant>> _variantsMap = {};
  Map<String, String> _categoryGroupLookup = {};
  String _selectedCategoryFilter = 'All';
  bool _inStockOnly = false;
  bool _isCompactListView = false;

  // Status & Feedback
  bool _isLoading = true;
  bool _isProcessingSale = false;
  String? _loadError;
  String? _scannerFeedback;
  bool _scannerFeedbackIsError = false;

  @override
  void initState() {
    super.initState();
    _loadInitialData(showFullLoader: true, requestScannerFocus: true);
  }

  @override
  void dispose() {
    _barcodeScanController.dispose();
    _searchController.dispose();
    _discountController.dispose();
    _taxController.dispose();
    _paidAmountController.dispose();
    _barcodeFocus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Loads products, customers, variants, and configured categories from SQLite.
  /// Preserves the current cart when refreshing.
  Future<void> _loadInitialData({
    bool showFullLoader = false,
    bool requestScannerFocus = false,
    bool showRefreshToast = false,
  }) async {
    setState(() {
      if (showFullLoader) {
        _isLoading = true;
      }
      _loadError = null;
    });

    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _customerRepo.getAllCustomers(),
        _compatRepo.getCategories(),
        _compatRepo.getVariantsMapForAllProducts(),
      ]);

      if (!mounted) return;

      final products = results[0] as List<Product>;
      final customers = results[1] as List<Customer>;
      final managedCategories = results[2] as List<AccessoryCategory>;
      final variantsMap = results[3] as Map<int, List<SellableProductVariant>>;

      final groupLookup = <String, String>{
        for (final c in managedCategories)
          c.name.trim().toLowerCase(): c.groupType,
      };

      // Re-sync selected customer reference so UI never holds a stale instance
      Customer? syncedCustomer;
      if (_selectedCustomer?.id != null) {
        for (final c in customers) {
          if (c.id == _selectedCustomer!.id) {
            syncedCustomer = c;
            break;
          }
        }
      }

      // Refresh cart maxStock bounds against latest SQLite stock without clearing cart
      final productById = <int, Product>{
        for (final p in products)
          if (p.id != null) p.id!: p,
      };
      for (int i = 0; i < _cart.length; i++) {
        final item = _cart[i];
        final latest = productById[item.productId];
        if (latest != null) {
          final clampedQty = latest.currentQuantity > 0
              ? item.quantity.clamp(1, latest.currentQuantity)
              : item.quantity;
          _cart[i] = CartItem(
            productId: item.productId,
            productName: latest.name,
            sku: latest.sku,
            barcode: latest.barcode,
            unitPrice: item.unitPrice,
            buyingPrice: item.buyingPrice,
            unit: latest.unit,
            quantity: clampedQty,
            maxStock: latest.currentQuantity,
          );
        }
      }

      setState(() {
        _allProducts = products;
        _customers = customers;
        _selectedCustomer = syncedCustomer;
        _managedCategories = managedCategories;
        _variantsMap = variantsMap;
        _categoryGroupLookup = groupLookup;
        _isLoading = false;
      });
      _applyProductFilters();

      if (showRefreshToast) {
        _showToast('Products and customers refreshed.');
      }

      if (requestScannerFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _barcodeFocus.requestFocus();
        });
      }
    } catch (e) {
      debugPrint('Error loading POS data: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to load POS catalog: $e';
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Category Resolution & Filtering (Uses Configured SQLite Categories)
  // ---------------------------------------------------------------------------

  String _resolveGroupForProduct(Product p) {
    final rawCat = p.category?.trim() ?? '';
    if (rawCat.isNotEmpty) {
      final lower = rawCat.toLowerCase();
      final mapped = _categoryGroupLookup[lower];
      if (mapped != null) return mapped;
      if (lower.contains('laptop') ||
          lower.contains('keyboard') ||
          lower.contains('ram') ||
          lower.contains('ssd') ||
          lower.contains('hub')) {
        return 'laptop';
      }
    }
    if (p.deviceType == 'laptop') return 'laptop';
    if (p.deviceType == 'mobile') return 'mobile';
    return rawCat.isEmpty ? 'other' : 'mobile';
  }

  List<String> get _categoryFilterChips {
    final chips = <String>['All', 'Mobile Accessories', 'Laptop Accessories'];

    // Include actual configured categories that exist on products or in managed categories
    final configuredNames = <String>{
      ..._managedCategories
          .map((c) => c.name.trim())
          .where((s) => s.isNotEmpty),
      ..._allProducts
          .map((p) => p.category?.trim() ?? '')
          .where((s) => s.isNotEmpty),
    }.toList()..sort();

    // Prioritize categories that currently have products so the strip stays immediately useful
    final usedLower = _allProducts
        .map((p) => p.category?.trim().toLowerCase() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();
    final usedFirst = configuredNames
        .where((name) => usedLower.contains(name.toLowerCase()))
        .toList();
    final unusedRest = configuredNames
        .where((name) => !usedLower.contains(name.toLowerCase()))
        .toList();

    chips.addAll(usedFirst);
    chips.addAll(unusedRest);

    final hasUncategorized = _allProducts.any(
      (p) => p.category == null || p.category!.trim().isEmpty,
    );
    if (hasUncategorized) {
      chips.add('Other');
    }
    return chips;
  }

  void _applyProductFilters() {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _allProducts.where((p) {
      if (_inStockOnly && p.currentQuantity <= 0) return false;

      // Category / group filter
      bool matchesCategory = true;
      if (_selectedCategoryFilter == 'Mobile Accessories') {
        matchesCategory = _resolveGroupForProduct(p) == 'mobile';
      } else if (_selectedCategoryFilter == 'Laptop Accessories') {
        matchesCategory = _resolveGroupForProduct(p) == 'laptop';
      } else if (_selectedCategoryFilter == 'Other') {
        matchesCategory =
            (p.category == null || p.category!.trim().isEmpty) ||
            _resolveGroupForProduct(p) == 'other';
      } else if (_selectedCategoryFilter != 'All') {
        matchesCategory =
            (p.category?.trim().toLowerCase() ?? '') ==
            _selectedCategoryFilter.toLowerCase();
      }
      if (!matchesCategory) return false;

      if (query.isEmpty) return true;

      final variants = p.id != null
          ? (_variantsMap[p.id!] ?? const <SellableProductVariant>[])
          : const <SellableProductVariant>[];
      return p.name.toLowerCase().contains(query) ||
          (p.sku?.toLowerCase().contains(query) ?? false) ||
          (p.barcode?.toLowerCase().contains(query) ?? false) ||
          (p.brand?.toLowerCase().contains(query) ?? false) ||
          (p.category?.toLowerCase().contains(query) ?? false) ||
          variants.any(
            (v) =>
                (v.sku?.toLowerCase().contains(query) ?? false) ||
                (v.barcode?.toLowerCase().contains(query) ?? false),
          );
    }).toList();

    // Sort in-stock products before out-of-stock products for faster billing
    filtered.sort((a, b) {
      final aInStock = a.currentQuantity > 0 ? 0 : 1;
      final bInStock = b.currentQuantity > 0 ? 0 : 1;
      if (aInStock != bInStock) return aInStock.compareTo(bInStock);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    setState(() {
      _filteredProducts = filtered;
    });
  }

  // ---------------------------------------------------------------------------
  // Hardware Barcode / SKU Scanner
  // ---------------------------------------------------------------------------

  Future<void> _onBarcodeSubmitted(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;

    final product = await _productRepo.getProductByBarcodeOrSku(code);
    _barcodeScanController.clear();
    if (mounted) _barcodeFocus.requestFocus();

    if (product == null) {
      setState(() {
        _scannerFeedback = 'Barcode / SKU "$code" not found.';
        _scannerFeedbackIsError = true;
      });
      _showToast('Barcode / SKU "$code" not found.', isError: true);
      return;
    }

    if (product.currentQuantity <= 0) {
      setState(() {
        _scannerFeedback = '"${product.name}" is out of stock.';
        _scannerFeedbackIsError = true;
      });
      _showToast('"${product.name}" is out of stock.', isError: true);
      return;
    }

    final added = _addToCart(product, silentToast: true);
    if (added) {
      setState(() {
        _scannerFeedback = 'Added "${product.name}" ($code).';
        _scannerFeedbackIsError = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Cart Operations & Stock Validation
  // ---------------------------------------------------------------------------

  Product? _findProductById(int productId) {
    for (final p in _allProducts) {
      if (p.id == productId) return p;
    }
    return null;
  }

  int _cartQuantityForProduct(int? productId) {
    if (productId == null) return 0;
    for (final item in _cart) {
      if (item.productId == productId) return item.quantity;
    }
    return 0;
  }

  bool _addToCart(Product product, {bool silentToast = false}) {
    if (product.id == null) return false;
    if (product.currentQuantity <= 0) {
      _showToast(
        '"${product.name}" is out of stock and cannot be added.',
        isError: true,
      );
      return false;
    }

    final existingIndex = _cart.indexWhere(
      (item) => item.productId == product.id,
    );

    if (existingIndex >= 0) {
      if (_cart[existingIndex].quantity >= product.currentQuantity) {
        _showToast(
          'Stock limit reached for "${product.name}" (${product.currentQuantity} ${product.unit} available).',
          isError: true,
        );
        return false;
      }
      setState(() {
        _cart[existingIndex].quantity++;
      });
      if (!silentToast) {
        _showToast(
          '"${product.name}" quantity updated to ${_cart[existingIndex].quantity}.',
        );
      }
      return true;
    }

    setState(() {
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
    });
    if (!silentToast) {
      _showToast('Added "${product.name}" to cart.');
    }
    return true;
  }

  void _incrementCartItem(int index) {
    final item = _cart[index];
    final maxStock =
        _findProductById(item.productId)?.currentQuantity ?? item.maxStock;
    if (item.quantity >= maxStock) {
      _showToast(
        'Cannot exceed available stock ($maxStock ${item.unit}).',
        isError: true,
      );
      return;
    }
    setState(() {
      item.quantity++;
    });
  }

  void _decrementCartItem(int index) {
    setState(() {
      if (_cart[index].quantity > 1) {
        _cart[index].quantity--;
      } else {
        _cart.removeAt(index);
      }
    });
  }

  void _removeCartItem(int index) {
    setState(() {
      _cart.removeAt(index);
    });
  }

  Future<void> _editCartItemQuantity(int index) async {
    final item = _cart[index];
    final maxStock =
        _findProductById(item.productId)?.currentQuantity ?? item.maxStock;
    final qtyCtrl = TextEditingController(text: '${item.quantity}');
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            void submit() {
              final parsed = int.tryParse(qtyCtrl.text.trim());
              if (parsed == null || parsed <= 0) {
                setDialogState(
                  () => errorText = 'Enter a quantity of at least 1.',
                );
                return;
              }
              if (parsed > maxStock) {
                setDialogState(
                  () => errorText =
                      'Only $maxStock ${item.unit} available in stock.',
                );
                return;
              }
              setState(() => item.quantity = parsed);
              Navigator.of(dialogCtx).pop();
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              title: Text(
                'Update Quantity',
                style: AppTheme.cardTitleStyle.copyWith(fontSize: 15),
              ),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productName,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Available stock: $maxStock ${item.unit}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: qtyCtrl,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onSubmitted: (_) => submit(),
                      decoration: InputDecoration(
                        labelText: 'Quantity (${item.unit})',
                        errorText: errorText,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(onPressed: submit, child: const Text('Update')),
              ],
            );
          },
        );
      },
    );
    qtyCtrl.dispose();
  }

  void _clearCart({bool keepCustomer = false}) {
    setState(() {
      _cart.clear();
      _discountInput = 0.0;
      _discountMode = _DiscountMode.fixed;
      _taxPercent = 0.0;
      _paymentMethod = 'Cash';
      _partialPaidAmount = 0.0;
      if (!keepCustomer) {
        _selectedCustomer = null;
      }
      _discountController.clear();
      _taxController.clear();
      _paidAmountController.clear();
      _scannerFeedback = null;
    });
  }

  // ---------------------------------------------------------------------------
  // Hold / Resume Sale (Session In-Memory)
  // ---------------------------------------------------------------------------

  void _holdCurrentSale() {
    if (_cart.isEmpty) {
      _showToast('Add items to the cart before holding a sale.', isError: true);
      return;
    }

    final snapshot = _HeldSale(
      id: 'HOLD-${_heldSales.length + 1}',
      heldAt: DateTime.now(),
      items: _cart
          .map(
            (i) => CartItem(
              productId: i.productId,
              productName: i.productName,
              sku: i.sku,
              barcode: i.barcode,
              unitPrice: i.unitPrice,
              buyingPrice: i.buyingPrice,
              unit: i.unit,
              quantity: i.quantity,
              maxStock: i.maxStock,
            ),
          )
          .toList(),
      customer: _selectedCustomer,
      discountInput: _discountInput,
      discountMode: _discountMode,
      taxPercent: _taxPercent,
      paymentMethod: _paymentMethod,
      partialPaidAmount: _partialPaidAmount,
    );

    setState(() {
      _heldSales.insert(0, snapshot);
    });
    _clearCart();
    _showToast('Sale placed on hold (${snapshot.id}).');
  }

  void _resumeHeldSale(int index) {
    final held = _heldSales[index];

    if (_cart.isNotEmpty) {
      _showToast(
        'Clear or complete the active cart before resuming a held sale.',
        isError: true,
      );
      return;
    }

    setState(() {
      _heldSales.removeAt(index);
      _cart
        ..clear()
        ..addAll(held.items);
      _selectedCustomer = held.customer;
      _discountInput = held.discountInput;
      _discountMode = held.discountMode;
      _taxPercent = held.taxPercent;
      _paymentMethod = held.paymentMethod;
      _partialPaidAmount = held.partialPaidAmount;

      _discountController.text = _discountInput > 0
          ? _formatCleanNumber(_discountInput)
          : '';
      _taxController.text = _taxPercent > 0
          ? _formatCleanNumber(_taxPercent)
          : '';
      _paidAmountController.text = _partialPaidAmount > 0
          ? _formatCleanNumber(_partialPaidAmount)
          : '';
    });
    _showToast('Resumed ${held.id}.');
  }

  void _openHeldSalesDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Text('Held Sales', style: AppTheme.cardTitleStyle),
          content: SizedBox(
            width: 440,
            child: _heldSales.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'No sales are currently on hold.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _heldSales.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: AppColors.cardBorder),
                      itemBuilder: (ctx, idx) {
                        final h = _heldSales[idx];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          title: Text(
                            '${h.id} • ${h.customer?.name ?? 'Walk-in Customer'}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            '${h.items.length} item(s) • ${h.totalUnits} unit(s) • ${DashboardFormatters.currency(h.subtotal)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton(
                                onPressed: () {
                                  Navigator.of(dialogCtx).pop();
                                  _resumeHeldSale(idx);
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(0, 28),
                                ),
                                child: const Text(
                                  'Resume',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Discard',
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 17,
                                  color: AppColors.danger,
                                ),
                                onPressed: () {
                                  setState(() => _heldSales.removeAt(idx));
                                  Navigator.of(dialogCtx).pop();
                                  if (_heldSales.isNotEmpty) {
                                    _openHeldSalesDialog();
                                  }
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Accounting Calculations (Preserves Existing Formulas)
  // ---------------------------------------------------------------------------

  double _calculateSubtotal() {
    return _cart.fold<double>(0.0, (sum, item) => sum + item.subtotal);
  }

  double _calculateDiscountAmount() {
    final subtotal = _calculateSubtotal();
    if (subtotal <= 0 || _discountInput <= 0) return 0.0;
    if (_discountMode == _DiscountMode.percent) {
      final clampedPct = _discountInput.clamp(0.0, 100.0);
      return (subtotal * clampedPct) / 100.0;
    }
    return _discountInput.clamp(0.0, subtotal);
  }

  double _calculateTax() {
    final taxable = _calculateSubtotal() - _calculateDiscountAmount();
    if (taxable <= 0 || _taxPercent <= 0) return 0.0;
    return (taxable * _taxPercent.clamp(0.0, 100.0)) / 100.0;
  }

  double _calculateNetTotal() {
    final sub = _calculateSubtotal();
    final net = (sub - _calculateDiscountAmount()) + _calculateTax();
    return net > 0 ? net : 0.0;
  }

  double _calculateProfit() {
    return _cart.fold<double>(0.0, (sum, item) => sum + item.profit) -
        _calculateDiscountAmount();
  }

  double _effectivePaidAmount() {
    final netTotal = _calculateNetTotal();
    if (_paymentMethod == 'Cash' || _paymentMethod == 'Bank') {
      return netTotal;
    }
    if (_paymentMethod == 'Udhaar') {
      return 0.0;
    }
    return _partialPaidAmount.clamp(0.0, netTotal);
  }

  double _effectiveRemainingBalance() {
    final rem = _calculateNetTotal() - _effectivePaidAmount();
    return rem > 0 ? rem : 0.0;
  }

  String? _validateCheckout() {
    if (_cart.isEmpty) return null; // Handled by empty-cart disabled state

    final subtotal = _calculateSubtotal();
    if (_discountInput < 0) {
      return 'Discount cannot be negative.';
    }
    if (_discountMode == _DiscountMode.fixed && _discountInput > subtotal) {
      return 'Discount cannot exceed subtotal (${DashboardFormatters.currency(subtotal)}).';
    }
    if (_discountMode == _DiscountMode.percent && _discountInput > 100) {
      return 'Percentage discount cannot exceed 100%.';
    }
    if (_taxPercent < 0 || _taxPercent > 100) {
      return 'Tax / GST must be between 0% and 100%.';
    }

    // Stock verification against latest loaded inventory
    for (final item in _cart) {
      final latest = _findProductById(item.productId);
      final maxStock = latest?.currentQuantity ?? item.maxStock;
      if (maxStock <= 0) {
        return '"${item.productName}" is out of stock. Remove it to proceed.';
      }
      if (item.quantity > maxStock) {
        return '"${item.productName}" exceeds available stock ($maxStock ${item.unit}).';
      }
    }

    final netTotal = _calculateNetTotal();
    if (_paymentMethod == 'Udhaar' && _selectedCustomer == null) {
      return 'Select or add a customer to record a Balance sale.';
    }

    if (_paymentMethod == 'Partial') {
      if (_selectedCustomer == null) {
        return 'Select or add a customer for Partial payment tracking.';
      }
      if (_partialPaidAmount <= 0) {
        return 'Enter a paid amount greater than 0, or switch to Balance.';
      }
      if (_partialPaidAmount >= netTotal) {
        return 'Paid amount covers the full total. Use Cash or Bank instead.';
      }
    }

    return null;
  }

  bool get _canCheckout =>
      !_isProcessingSale && _cart.isNotEmpty && _validateCheckout() == null;

  String _formatCleanNumber(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(2);
  }

  // ---------------------------------------------------------------------------
  // Draft Receipt Preview & Checkout Submission
  // ---------------------------------------------------------------------------

  Sale _buildSaleRecord({required String invoiceNumber}) {
    final subtotal = _calculateSubtotal();
    final appliedDiscount = _calculateDiscountAmount();
    final tax = _calculateTax();
    final netTotal = _calculateNetTotal();
    final profit = _calculateProfit();
    final paid = _effectivePaidAmount();
    final due = _effectiveRemainingBalance();

    String paymentStatus = 'Paid';
    if (due >= netTotal && netTotal > 0) {
      paymentStatus = 'Udhaar';
    } else if (due > 0) {
      paymentStatus = 'Partial';
    }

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
      discount: appliedDiscount,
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
    sale.cartItems = List<CartItem>.from(_cart);
    return sale;
  }

  void _openDraftReceiptPreview() {
    if (_cart.isEmpty) return;
    final draft = _buildSaleRecord(invoiceNumber: 'DRAFT-PREVIEW');
    _invoiceService.openInvoicePreview(context, draft);
  }

  Future<void> _processCheckout() async {
    if (_cart.isEmpty) {
      _showToast('Cart is empty. Add products to checkout.', isError: true);
      return;
    }

    final validationError = _validateCheckout();
    if (validationError != null) {
      _showToast(validationError, isError: true);
      return;
    }

    setState(() => _isProcessingSale = true);

    try {
      final invoiceNumber =
          'INV-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}';
      final sale = _buildSaleRecord(invoiceNumber: invoiceNumber);

      final saleId = await _saleRepo.addSale(sale);
      sale.id = saleId;

      if (!mounted) return;
      _clearCart();
      await _loadInitialData(requestScannerFocus: false);
      if (!mounted) return;
      _showCheckoutSuccessDialog(sale);
    } catch (e) {
      _showToast('Checkout failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isProcessingSale = false);
      }
    }
  }

  void _showCheckoutSuccessDialog(Sale sale) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          contentPadding: const EdgeInsets.all(22),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: AppColors.successLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.success,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Sale Completed',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Invoice ${sale.invoiceNo} saved successfully.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: AppTheme.subtlePanelDecoration(),
                  child: Column(
                    children: [
                      _summaryDialogRow(
                        'Customer',
                        sale.customerName ?? 'Walk-in Customer',
                      ),
                      const SizedBox(height: 5),
                      _summaryDialogRow(
                        'Items',
                        '${sale.quantity} unit${sale.quantity == 1 ? '' : 's'}',
                      ),
                      const SizedBox(height: 5),
                      _summaryDialogRow('Payment Method', sale.paymentMethod),
                      const SizedBox(height: 5),
                      _summaryDialogRow(
                        'Grand Total',
                        DashboardFormatters.currency(
                          sale.totalAmount,
                          showDecimals: true,
                        ),
                        valueColor: AppColors.primaryDark,
                        isBold: true,
                      ),
                      if (sale.dueAmount > 0) ...[
                        const SizedBox(height: 5),
                        _summaryDialogRow(
                          'Remaining Balance',
                          DashboardFormatters.currency(
                            sale.dueAmount,
                            showDecimals: true,
                          ),
                          valueColor: AppColors.danger,
                          isBold: true,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _invoiceService.openInvoicePreview(context, sale);
                    },
                    icon: const Icon(Icons.print_outlined, size: 17),
                    label: const Text('Print Receipt'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _barcodeFocus.requestFocus();
                    },
                    child: const Text('New Sale'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _summaryDialogRow(
    String label,
    String value, {
    Color? valueColor,
    bool isBold = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 13 : 12.5,
            fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
            color: valueColor ?? AppColors.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Customer Search, Select & Registration Dialogs
  // ---------------------------------------------------------------------------

  Future<void> _openCustomerSelectorDialog() async {
    final searchCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final matching = _customers.where((c) {
              if (q.isEmpty) return true;
              return c.name.toLowerCase().contains(q) ||
                  (c.phone?.toLowerCase().contains(q) ?? false);
            }).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              ),
              titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
              contentPadding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
              title: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Select Customer',
                      style: AppTheme.cardTitleStyle,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(dialogCtx).pop();
                      _openAddNewCustomerDialog();
                    },
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                    label: const Text('Add New'),
                  ),
                ],
              ),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search customer by name or phone...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        suffixIcon: searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setDialogState(() {});
                                },
                              )
                            : null,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 310),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          // Default Walk-in Option
                          ListTile(
                            dense: true,
                            selected: _selectedCustomer == null,
                            selectedTileColor: AppColors.primaryLight,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                            ),
                            leading: const Icon(
                              Icons.person_outline_rounded,
                              size: 18,
                              color: AppColors.secondary,
                            ),
                            title: const Text(
                              'Walk-in Customer',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            subtitle: const Text(
                              'Standard cash / bank counter sale',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            trailing: _selectedCustomer == null
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: AppColors.primaryDark,
                                  )
                                : null,
                            onTap: () {
                              setState(() => _selectedCustomer = null);
                              Navigator.of(dialogCtx).pop();
                            },
                          ),
                          const Divider(
                            height: 10,
                            color: AppColors.cardBorder,
                          ),
                          if (matching.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: Text(
                                  'No matching customers found.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            )
                          else
                            ...matching.map((c) {
                              final isSelected = _selectedCustomer?.id == c.id;
                              final hasDue = c.outstandingBalance > 0;
                              return ListTile(
                                dense: true,
                                selected: isSelected,
                                selectedTileColor: AppColors.primaryLight,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusSm,
                                  ),
                                ),
                                leading: CircleAvatar(
                                  radius: 15,
                                  backgroundColor: hasDue
                                      ? AppColors.dangerLight
                                      : AppColors.surfaceSubtle,
                                  child: Text(
                                    c.name.isNotEmpty
                                        ? c.name[0].toUpperCase()
                                        : 'C',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: hasDue
                                          ? AppColors.danger
                                          : AppColors.secondary,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  c.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  c.phone?.isNotEmpty == true
                                      ? c.phone!
                                      : (c.address?.isNotEmpty == true
                                            ? c.address!
                                            : 'No contact number'),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                trailing: hasDue
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.dangerLight,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          'Due: ${DashboardFormatters.currency(c.outstandingBalance)}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.danger,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      )
                                    : const Text(
                                        'Settled',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.success,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                onTap: () {
                                  setState(() => _selectedCustomer = c);
                                  Navigator.of(dialogCtx).pop();
                                },
                              );
                            }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
    searchCtrl.dispose();
  }

  void _openAddNewCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    String? nameError;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          InputDecoration buildFieldDecoration({
            required String label,
            required IconData icon,
            String? errorText,
          }) {
            return InputDecoration(
              labelText: label,
              labelStyle: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
              floatingLabelStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
              prefixIcon: Icon(icon, size: 18, color: AppColors.textSecondary),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              errorText: errorText,
            );
          }

          return AlertDialog(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
            contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            title: const Text(
              'Add New Customer',
              style: AppTheme.cardTitleStyle,
            ),
            content: SizedBox(
              width: 310,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration: buildFieldDecoration(
                      label: 'Customer Name *',
                      icon: Icons.person_outline_rounded,
                      errorText: nameError,
                    ),
                  ),
                  const SizedBox(height: 11),
                  TextField(
                    controller: phoneCtrl,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration: buildFieldDecoration(
                      label: 'Phone / WhatsApp',
                      icon: Icons.phone_outlined,
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 11),
                  TextField(
                    controller: addrCtrl,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: AppColors.textPrimary,
                    ),
                    decoration: buildFieldDecoration(
                      label: 'Address / Area',
                      icon: Icons.location_on_outlined,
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
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) {
                    setDialogState(
                      () => nameError = 'Customer name is required.',
                    );
                    return;
                  }
                  final customer = Customer(
                    name: name,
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
                  Customer selected = customer;
                  for (final c in allCust) {
                    if (c.id == id) {
                      selected = c;
                      break;
                    }
                  }
                  if (!mounted) return;
                  setState(() {
                    _customers = allCust;
                    _selectedCustomer = selected;
                  });
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                  }
                  _showToast('Customer "${customer.name}" added and selected.');
                },
                child: const Text('Save Customer'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showKeyboardShortcutsDialog() {
    const shortcuts = <({String key, String label})>[
      (key: 'F2', label: 'Focus barcode scanner'),
      (key: 'F3', label: 'Search products'),
      (key: 'F4', label: 'Select customer'),
      (key: 'F8', label: 'Hold current sale'),
      (key: 'F9', label: 'Complete sale'),
    ];

    showDialog<void>(
      context: context,
      barrierColor: AppColors.secondary.withValues(alpha: 0.35),
      builder: (dialogCtx) {
        return Dialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shadowColor: AppColors.secondary.withValues(alpha: 0.14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Keyboard Shortcuts',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                        tooltip: 'Close',
                        visualDensity: VisualDensity.compact,
                        splashRadius: 16,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.cardBorder),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 8,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < shortcuts.length; i++) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  shortcuts[i].label,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                constraints: const BoxConstraints(minWidth: 34),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: AppColors.borderStrong,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: AppColors.cardBorder,
                                      offset: Offset(0, 1.5),
                                      blurRadius: 0,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  shortcuts[i].key,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.secondary,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i < shortcuts.length - 1)
                          const Divider(height: 1, color: AppColors.surfaceSubtle),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.danger : AppColors.secondary,
        duration: const Duration(milliseconds: 1800),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build Root Layout + Safe Function-Key Desktop Shortcuts
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.f2): () =>
            _barcodeFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f3): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.f4):
            _openCustomerSelectorDialog,
        const SingleActivator(LogicalKeyboardKey.f8): () {
          if (_cart.isNotEmpty) _holdCurrentSale();
        },
        const SingleActivator(LogicalKeyboardKey.f9): () {
          if (_canCheckout) _processCheckout();
        },
      },
      child: Focus(
        autofocus: false,
        child: ResponsiveScaffold(
          title: 'POS - Point of Sale',
          currentRoute: '/add_sale',
          actions: [
            if (_heldSales.isNotEmpty) ...[
              OutlinedButton.icon(
                onPressed: _openHeldSalesDialog,
                icon: const Icon(
                  Icons.pause_circle_outline_rounded,
                  size: 16,
                  color: AppColors.warning,
                ),
                label: Text('Held (${_heldSales.length})'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.cardBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 8),
            ],
            IconButton(
              onPressed: _showKeyboardShortcutsDialog,
              tooltip: 'Keyboard Shortcuts',
              visualDensity: VisualDensity.compact,
              splashRadius: 18,
              icon: const Icon(
                Icons.keyboard_outlined,
                size: 19,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
          ],
          body: _isLoading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppColors.primary),
                      SizedBox(height: 12),
                      Text(
                        'Loading products and customers...',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                )
              : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          size: 32,
                          color: AppColors.danger,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _loadError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton.icon(
                          onPressed: () =>
                              _loadInitialData(showFullLoader: true),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final bool twoPanel = constraints.maxWidth >= 780;
                    if (twoPanel) {
                      final int leftFlex = constraints.maxWidth >= 1060
                          ? 60
                          : 54;
                      final int rightFlex = 100 - leftFlex;
                      return Row(
                        children: [
                          Expanded(
                            flex: leftFlex,
                            child: _buildProductsPanel(),
                          ),
                          const VerticalDivider(
                            width: 1,
                            color: AppColors.cardBorder,
                          ),
                          Expanded(flex: rightFlex, child: _buildCartPanel()),
                        ],
                      );
                    }

                    // Compact window fallback (below 780px content width)
                    return Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: const BoxDecoration(
                            color: AppColors.primaryLight,
                            border: Border(
                              bottom: BorderSide(color: AppColors.accentSoft),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Cart: ${_cart.length} item${_cart.length == 1 ? '' : 's'} • ${DashboardFormatters.currency(_calculateNetTotal())}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDark,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _showCompactCartBottomSheet,
                                icon: const Icon(
                                  Icons.shopping_cart_outlined,
                                  size: 15,
                                ),
                                label: const Text('Open Cart'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  minimumSize: const Size(0, 32),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(child: _buildProductsPanel()),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Left Panel: Scanner, Search, Category Filters & Product Grid / List
  // ---------------------------------------------------------------------------

  Widget _buildProductsPanel() {
    final chips = _categoryFilterChips;
    final inStockTotal = _allProducts
        .where((p) => p.currentQuantity > 0)
        .length;

    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          // Top Discovery Bar
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final scannerField = TextField(
                      controller: _barcodeScanController,
                      focusNode: _barcodeFocus,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Scan barcode or enter SKU (Enter)',
                        hintStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                        prefixIcon: const Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 19,
                          color: AppColors.primary,
                        ),
                        suffixIcon: _barcodeScanController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                tooltip: 'Clear scanner input',
                                onPressed: () {
                                  _barcodeScanController.clear();
                                  setState(() => _scannerFeedback = null);
                                  _barcodeFocus.requestFocus();
                                },
                              )
                            : const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: Center(
                                  widthFactor: 1,
                                  child: Text(
                                    'F2',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: _onBarcodeSubmitted,
                    );

                    final searchField = TextField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search name, SKU, barcode or brand',
                        hintStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          size: 19,
                          color: AppColors.textSecondary,
                        ),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 16),
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _searchController.clear();
                                  _applyProductFilters();
                                },
                              )
                            : const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: Center(
                                  widthFactor: 1,
                                  child: Text(
                                    'F3',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (_) => _applyProductFilters(),
                    );

                    if (constraints.maxWidth >= 560) {
                      return Row(
                        children: [
                          Expanded(flex: 5, child: scannerField),
                          const SizedBox(width: 10),
                          Expanded(flex: 5, child: searchField),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        scannerField,
                        const SizedBox(height: 8),
                        searchField,
                      ],
                    );
                  },
                ),

                if (_scannerFeedback != null) ...[
                  const SizedBox(height: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _scannerFeedbackIsError
                          ? AppColors.dangerLight
                          : AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(
                        color: _scannerFeedbackIsError
                            ? AppColors.danger.withValues(alpha: 0.3)
                            : AppColors.accentSoft,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _scannerFeedbackIsError
                              ? Icons.error_outline_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 14,
                          color: _scannerFeedbackIsError
                              ? AppColors.danger
                              : AppColors.primaryDark,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _scannerFeedback!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _scannerFeedbackIsError
                                  ? AppColors.danger
                                  : AppColors.primaryDark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _scannerFeedback = null),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: _scannerFeedbackIsError
                                ? AppColors.danger
                                : AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // Category Filter Bar + View Controls
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 30,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: chips.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (context, idx) =>
                              _buildCategoryChip(chips[idx]),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // In-stock filter toggle
                    InkWell(
                      onTap: () {
                        _inStockOnly = !_inStockOnly;
                        _applyProductFilters();
                      },
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      child: Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: _inStockOnly
                              ? AppColors.primaryLight
                              : AppColors.background,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          border: Border.all(
                            color: _inStockOnly
                                ? AppColors.primary
                                : AppColors.cardBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.inventory_2_outlined,
                              size: 13,
                              color: _inStockOnly
                                  ? AppColors.primaryDark
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'In Stock',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _inStockOnly
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _inStockOnly
                                    ? AppColors.primaryDark
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Grid / List Toggle
                    Container(
                      height: 30,
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _viewModeButton(
                            icon: Icons.grid_view_rounded,
                            tooltip: 'Grid View',
                            active: !_isCompactListView,
                            onTap: () =>
                                setState(() => _isCompactListView = false),
                          ),
                          _viewModeButton(
                            icon: Icons.view_list_rounded,
                            tooltip: 'Compact List View',
                            active: _isCompactListView,
                            onTap: () =>
                                setState(() => _isCompactListView = true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Status Count Bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: AppColors.background,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Showing ${_filteredProducts.length} of ${_allProducts.length} product${_allProducts.length == 1 ? '' : 's'} ($inStockTotal in stock)',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (_searchController.text.isNotEmpty ||
                    _selectedCategoryFilter != 'All' ||
                    _inStockOnly)
                  InkWell(
                    onTap: () {
                      _searchController.clear();
                      _selectedCategoryFilter = 'All';
                      _inStockOnly = false;
                      _applyProductFilters();
                    },
                    child: const Text(
                      'Reset Filters',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Products Grid / List Area (Independent Scroll)
          Expanded(
            child: _filteredProducts.isEmpty
                ? _buildEmptyProductsState(inStockTotal)
                : _isCompactListView
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    itemCount: _filteredProducts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, idx) =>
                        _buildCompactProductRow(_filteredProducts[idx]),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 230,
                          mainAxisExtent: 168,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: _filteredProducts.length,
                    itemBuilder: (context, idx) =>
                        _buildProductCard(_filteredProducts[idx]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _viewModeButton({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: active ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: active
                ? Border.all(color: AppColors.cardBorder, width: 0.8)
                : null,
          ),
          child: Icon(
            icon,
            size: 15,
            color: active ? AppColors.primary : AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChip(String label) {
    final isSelected = _selectedCategoryFilter == label;
    return InkWell(
      onTap: () {
        _selectedCategoryFilter = label;
        _applyProductFilters();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyProductsState(int inStockTotal) {
    final bool hasFilters =
        _searchController.text.isNotEmpty ||
        _selectedCategoryFilter != 'All' ||
        _inStockOnly;

    String title;
    String subtitle;
    if (_allProducts.isEmpty) {
      title = 'No products in catalog';
      subtitle = 'Add accessories in the Product Catalog to start billing.';
    } else if (_inStockOnly && inStockTotal == 0) {
      title = 'No products in stock';
      subtitle = 'All catalog items currently have zero available stock.';
    } else {
      title = 'No matching products';
      subtitle = 'Try a different search keyword, SKU, brand, or category.';
    }

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        decoration: AppTheme.cardDecoration(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 28,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            if (hasFilters) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  _searchController.clear();
                  _selectedCategoryFilter = 'All';
                  _inStockOnly = false;
                  _applyProductFilters();
                },
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('Clear Filters'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStockBadge(Product product) {
    final bool isOut = product.currentQuantity <= 0;
    final bool isLow =
        !isOut && product.currentQuantity < product.minStockLevel;

    final Color bg = isOut
        ? AppColors.dangerLight
        : isLow
        ? AppColors.warningLight
        : AppColors.successLight;
    final Color fg = isOut
        ? AppColors.danger
        : isLow
        ? AppColors.warning
        : AppColors.success;
    final String text = isOut
        ? 'Out of Stock'
        : isLow
        ? 'Low • ${product.currentQuantity} ${product.unit}'
        : '${product.currentQuantity} ${product.unit}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: fg,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildProductThumbnail(Product product, {double size = 40}) {
    final hasValidImage =
        product.imagePath != null &&
        product.imagePath!.isNotEmpty &&
        File(product.imagePath!).existsSync();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: AppColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasValidImage
          ? Image.file(File(product.imagePath!), fit: BoxFit.cover)
          : Center(
              child: Text(
                product.name.isNotEmpty ? product.name[0].toUpperCase() : 'P',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
            ),
    );
  }

  Widget _buildProductCard(Product product) {
    final bool isOut = product.currentQuantity <= 0;
    final int inCartQty = _cartQuantityForProduct(product.id);
    final String categoryText = (product.category?.trim().isNotEmpty ?? false)
        ? product.category!.trim()
        : 'Uncategorized';
    final String brandText = (product.brand?.trim().isNotEmpty ?? false)
        ? product.brand!.trim()
        : '';

    return Opacity(
      opacity: isOut ? 0.65 : 1.0,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: InkWell(
          onTap: () => _addToCart(product),
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          hoverColor: isOut ? Colors.transparent : AppColors.surfaceHover,
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: AppTheme.cardDecoration(
              borderColor: inCartQty > 0
                  ? AppColors.primary
                  : (isOut ? AppColors.cardBorder : null),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Stock status + In-cart badge
                Row(
                  children: [
                    _buildStockBadge(product),
                    const Spacer(),
                    if (inCartQty > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'In cart: $inCartQty',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 8),

                // Middle: Thumbnail + Name + Brand/Category
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildProductThumbnail(product, size: 42),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                                color: AppColors.textPrimary,
                                height: 1.25,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              brandText.isNotEmpty
                                  ? '$brandText • $categoryText'
                                  : categoryText,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const Divider(height: 10, color: AppColors.cardBorder),

                // Footer: Selling Price + Add Button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DashboardFormatters.currency(product.sellingPrice),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: isOut
                            ? AppColors.textMuted
                            : AppColors.primaryDark,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isOut
                            ? AppColors.surfaceSubtle
                            : AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                          color: isOut
                              ? AppColors.cardBorder
                              : AppColors.accentSoft,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isOut ? Icons.block_rounded : Icons.add_rounded,
                            size: 13,
                            color: isOut
                                ? AppColors.textMuted
                                : AppColors.primaryDark,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            isOut ? 'Unavailable' : 'Add',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isOut
                                  ? AppColors.textMuted
                                  : AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactProductRow(Product product) {
    final bool isOut = product.currentQuantity <= 0;
    final int inCartQty = _cartQuantityForProduct(product.id);
    final String categoryText = (product.category?.trim().isNotEmpty ?? false)
        ? product.category!.trim()
        : 'Uncategorized';
    final String brandText = (product.brand?.trim().isNotEmpty ?? false)
        ? product.brand!.trim()
        : '';

    return Opacity(
      opacity: isOut ? 0.65 : 1.0,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: InkWell(
          onTap: () => _addToCart(product),
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          hoverColor: isOut ? Colors.transparent : AppColors.surfaceHover,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(
                color: inCartQty > 0 ? AppColors.primary : AppColors.cardBorder,
              ),
            ),
            child: Row(
              children: [
                _buildProductThumbnail(product, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        brandText.isNotEmpty
                            ? '$brandText • $categoryText'
                            : categoryText,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _buildStockBadge(product),
                if (inCartQty > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'x$inCartQty',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 12),
                Text(
                  DashboardFormatters.currency(product.sellingPrice),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isOut ? AppColors.textMuted : AppColors.primaryDark,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  isOut
                      ? Icons.block_rounded
                      : Icons.add_circle_outline_rounded,
                  size: 18,
                  color: isOut ? AppColors.textMuted : AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Right Panel: Customer Selection, Independent Cart, Discount/Tax, Payment & Checkout
  // ---------------------------------------------------------------------------

  Widget _buildCartPanel() {
    final subtotal = _calculateSubtotal();
    final appliedDiscount = _calculateDiscountAmount();
    final tax = _calculateTax();
    final netTotal = _calculateNetTotal();
    final paidAmount = _effectivePaidAmount();
    final remainingBalance = _effectiveRemainingBalance();
    final totalUnits = _cart.fold<int>(0, (sum, i) => sum + i.quantity);
    final validationError = _validateCheckout();

    return Container(
      color: AppColors.surface,
      child: Column(
        children: [
          // 1. Pinned Customer Selection Header
          _buildCustomerHeader(),

          const Divider(height: 1, color: AppColors.cardBorder),

          // 2. Cart Toolbar (Item Count + Hold / Preview / Clear)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            color: AppColors.surface,
            child: Row(
              children: [
                Text(
                  'Cart',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '${_cart.length} item${_cart.length == 1 ? '' : 's'} • $totalUnits unit${totalUnits == 1 ? '' : 's'}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const Spacer(),
                if (_cart.isNotEmpty) ...[
                  Tooltip(
                    message: 'Hold Sale (F8)',
                    child: InkWell(
                      onTap: _holdCurrentSale,
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.pause_circle_outline_rounded,
                              size: 15,
                              color: AppColors.textSecondary,
                            ),
                            SizedBox(width: 3),
                            Text(
                              'Hold',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Preview Receipt',
                    child: InkWell(
                      onTap: _openDraftReceiptPreview,
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.receipt_long_outlined,
                              size: 15,
                              color: AppColors.primaryDark,
                            ),
                            SizedBox(width: 3),
                            Text(
                              'Preview',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Clear Cart',
                    child: InkWell(
                      onTap: () => _clearCart(),
                      borderRadius: BorderRadius.circular(4),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 15,
                              color: AppColors.danger,
                            ),
                            SizedBox(width: 2),
                            Text(
                              'Clear',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // 3. Independent Scrollable Cart List
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusMd,
                              ),
                              border: Border.all(color: AppColors.cardBorder),
                            ),
                            child: const Icon(
                              Icons.shopping_cart_outlined,
                              size: 22,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Cart is Empty',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'Scan a barcode or click a product on the left to start billing.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    itemCount: _cart.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 12, color: AppColors.cardBorder),
                    itemBuilder: (context, idx) => _buildCartRow(idx),
                  ),
          ),

          const Divider(height: 1, color: AppColors.cardBorder),

          // 4. Always-Visible Bottom Checkout Panel
          _buildCheckoutSection(
            subtotal: subtotal,
            appliedDiscount: appliedDiscount,
            tax: tax,
            netTotal: netTotal,
            paidAmount: paidAmount,
            remainingBalance: remainingBalance,
            validationError: validationError,
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerHeader() {
    final customer = _selectedCustomer;
    final hasDue = customer != null && customer.outstandingBalance > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _openCustomerSelectorDialog,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      border: Border.all(
                        color:
                            (_paymentMethod == 'Udhaar' ||
                                    _paymentMethod == 'Partial') &&
                                customer == null
                            ? AppColors.warning
                            : AppColors.cardBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          customer == null
                              ? Icons.person_outline_rounded
                              : Icons.person_rounded,
                          size: 17,
                          color: customer == null
                              ? AppColors.textSecondary
                              : AppColors.primaryDark,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                customer?.name ?? 'Walk-in Customer',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                customer == null
                                    ? 'Default counter sale • Press F4 to change'
                                    : (customer.phone?.isNotEmpty == true
                                          ? customer.phone!
                                          : 'Registered customer'),
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (customer != null)
                          InkWell(
                            onTap: () =>
                                setState(() => _selectedCustomer = null),
                            child: const Padding(
                              padding: EdgeInsets.all(2),
                              child: Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: AppColors.textMuted,
                              ),
                            ),
                          )
                        else
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _openAddNewCustomerDialog,
                icon: const Icon(
                  Icons.person_add_alt_1_outlined,
                  size: 15,
                  color: AppColors.primaryDark,
                ),
                label: const Text('New'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryDark,
                  backgroundColor: AppColors.primaryLight,
                  side: const BorderSide(color: AppColors.accentSoft),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  minimumSize: const Size(0, 42),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (customer != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: hasDue
                        ? AppColors.dangerLight
                        : AppColors.successLight,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    hasDue
                        ? 'Outstanding Balance: ${DashboardFormatters.currency(customer.outstandingBalance)}'
                        : 'Account Settled (Rs 0 due)',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: hasDue ? AppColors.danger : AppColors.success,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (customer.address != null &&
                    customer.address!.trim().isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      customer.address!.trim(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppColors.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCartRow(int idx) {
    final item = _cart[idx];
    final prod = _findProductById(item.productId);
    final brand = prod?.brand?.trim() ?? '';
    final maxStock = prod?.currentQuantity ?? item.maxStock;
    final atLimit = item.quantity >= maxStock;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.productName,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                  color: AppColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 1),
              Text(
                '${brand.isNotEmpty ? '$brand • ' : ''}${DashboardFormatters.currency(item.unitPrice)} / ${item.unit}',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Quantity Stepper + Click-to-Edit Quantity
        Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(AppTheme.radiusSm),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () => _decrementCartItem(idx),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(5),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  child: Icon(
                    Icons.remove_rounded,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              Tooltip(
                message: 'Click to edit quantity (Max: $maxStock)',
                child: InkWell(
                  onTap: () => _editCartItemQuantity(idx),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 28),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    color: AppColors.surface,
                    alignment: Alignment.center,
                    child: Text(
                      '${item.quantity}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
              InkWell(
                onTap: () => _incrementCartItem(idx),
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 5,
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: 14,
                    color: atLimit ? AppColors.textMuted : AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 72,
          child: Text(
            DashboardFormatters.currency(item.subtotal),
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
              color: AppColors.textPrimary,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Remove item',
          icon: const Icon(
            Icons.close_rounded,
            size: 16,
            color: AppColors.textMuted,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
          onPressed: () => _removeCartItem(idx),
        ),
      ],
    );
  }

  Widget _buildCheckoutSection({
    required double subtotal,
    required double appliedDiscount,
    required double tax,
    required double netTotal,
    required double paidAmount,
    required double remainingBalance,
    required String? validationError,
  }) {
    final bool needsCustomer =
        _paymentMethod == 'Udhaar' || _paymentMethod == 'Partial';
    final double? projectedBalance =
        (_selectedCustomer != null && needsCustomer && remainingBalance > 0)
        ? _selectedCustomer!.outstandingBalance + remainingBalance
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Discount (Rs or %) & Tax / GST (%)
          Row(
            children: [
              Expanded(
                flex: 6,
                child: TextField(
                  controller: _discountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: _decimalInputFormatters,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    labelText: _discountMode == _DiscountMode.fixed
                        ? 'Discount (${AppStrings.currency})'
                        : 'Discount (%)',
                    labelStyle: const TextStyle(fontSize: 11.5),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    suffixIcon: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _discountModeChip(
                              AppStrings.currency,
                              _DiscountMode.fixed,
                            ),
                            _discountModeChip('%', _DiscountMode.percent),
                          ],
                        ),
                      ),
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      minHeight: 26,
                      minWidth: 52,
                    ),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _discountInput = double.tryParse(val.trim()) ?? 0.0;
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: TextField(
                  controller: _taxController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: _decimalInputFormatters,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Tax / GST (%)',
                    labelStyle: TextStyle(fontSize: 11.5),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onChanged: (val) {
                    setState(() {
                      _taxPercent = double.tryParse(val.trim()) ?? 0.0;
                    });
                  },
                ),
              ),
            ],
          ),

          const SizedBox(height: 9),

          // Payment Methods Segmented Row
          Row(
            children: ['Cash', 'Bank', 'Udhaar', 'Partial'].map((method) {
              final bool active = _paymentMethod == method;
              final bool isLast = method == 'Partial';
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 6),
                  child: InkWell(
                    onTap: () {
                      setState(() {
                        _paymentMethod = method;
                        if (method != 'Partial') {
                          _partialPaidAmount = 0.0;
                          _paidAmountController.clear();
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? AppColors.secondary : AppColors.surface,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                          color: active
                              ? AppColors.secondary
                              : AppColors.cardBorder,
                        ),
                      ),
                      child: Text(
                        method == 'Udhaar' ? 'Balance' : method,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: active
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: active
                              ? Colors.white
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

          // Conditional Partial Payment Input
          if (_paymentMethod == 'Partial') ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _paidAmountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: _decimalInputFormatters,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.success,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Paid Amount (${AppStrings.currency})',
                      labelStyle: const TextStyle(fontSize: 11.5),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _partialPaidAmount = double.tryParse(val.trim()) ?? 0.0;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Remaining',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.danger,
                        ),
                      ),
                      Text(
                        DashboardFormatters.currency(remainingBalance),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          // Projected Customer Balance for Udhaar / Partial
          if (projectedBalance != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.warningLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_selectedCustomer!.name} new balance:',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    DashboardFormatters.currency(projectedBalance),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.danger,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 9),

          // Financial Summary Box
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              children: [
                _summaryLine(
                  'Subtotal',
                  DashboardFormatters.currency(subtotal),
                ),
                const SizedBox(height: 3),
                _summaryLine(
                  _discountMode == _DiscountMode.percent && _discountInput > 0
                      ? 'Discount (${_formatCleanNumber(_discountInput)}%)'
                      : 'Discount',
                  appliedDiscount > 0
                      ? '- ${DashboardFormatters.currency(appliedDiscount)}'
                      : DashboardFormatters.currency(0),
                  valueColor: appliedDiscount > 0
                      ? AppColors.danger
                      : AppColors.textSecondary,
                ),
                const SizedBox(height: 3),
                _summaryLine(
                  _taxPercent > 0
                      ? 'Tax / GST (${_formatCleanNumber(_taxPercent)}%)'
                      : 'Tax / GST',
                  tax > 0
                      ? '+ ${DashboardFormatters.currency(tax, showDecimals: true)}'
                      : DashboardFormatters.currency(0),
                  valueColor: AppColors.textSecondary,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Divider(height: 1, color: AppColors.cardBorder),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Grand Total',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      DashboardFormatters.currency(
                        netTotal,
                        showDecimals: true,
                      ),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primaryDark,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Paid: ${DashboardFormatters.currency(paidAmount)}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.success,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'Remaining: ${DashboardFormatters.currency(remainingBalance)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: remainingBalance > 0
                            ? AppColors.danger
                            : AppColors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (validationError != null) ...[
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.dangerLight,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: AppColors.danger,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      validationError,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                  if (needsCustomer && _selectedCustomer == null)
                    InkWell(
                      onTap: _openCustomerSelectorDialog,
                      child: const Text(
                        'Select',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primaryDark,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),

          // Primary Checkout Button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _canCheckout ? _processCheckout : null,
              icon: _isProcessingSale
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: Text(
                _isProcessingSale
                    ? 'PROCESSING SALE...'
                    : 'COMPLETE SALE & PRINT RECEIPT',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  letterSpacing: 0.2,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.surfaceSubtle,
                disabledForegroundColor: AppColors.textMuted,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _discountModeChip(String label, _DiscountMode mode) {
    final active = _discountMode == mode;
    return InkWell(
      onTap: () => setState(() => _discountMode = mode),
      borderRadius: BorderRadius.circular(3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _summaryLine(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: valueColor ?? AppColors.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  void _showCompactCartBottomSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.88,
        child: StatefulBuilder(builder: (sheetCtx, _) => _buildCartPanel()),
      ),
    );
  }
}
