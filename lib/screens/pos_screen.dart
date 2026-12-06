import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../database/compatibility_repository.dart';
import '../database/customer_repository.dart';
import '../database/product_repository.dart';
import '../database/sale_repository.dart';
import '../database/settings_repository.dart';
import '../models/cart_item_model.dart';
import '../models/compatibility_models.dart';
import '../models/customer_model.dart';
import '../models/dashboard_models.dart';
import '../models/product_model.dart';
import '../models/sale_model.dart';
import '../services/invoice_service.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../utils/costing_utils.dart';
import '../utils/inventory_exceptions.dart';
import '../widgets/app_shell.dart';
import '../widgets/responsive_scaffold.dart';

enum _DiscountMode { fixed, percent }

enum _PaymentStatusOption { paid, partial, unpaid }

enum _BusinessKind { merchandise, accessories, clothing, showroom }

class _HeldSale {
  final String id;
  final DateTime heldAt;
  final List<CartItem> items;
  final Customer? customer;
  final double discountInput;
  final _DiscountMode discountMode;
  final double taxPercent;
  final String paymentMethod;
  final _PaymentStatusOption paymentStatusOption;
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
    required this.paymentStatusOption,
    required this.partialPaidAmount,
  });

  double get subtotal => items.fold<double>(0.0, (sum, i) => sum + i.subtotal);
  int get totalUnits => items.fold<int>(0, (sum, i) => sum + i.quantity);
}

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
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
  final SettingsRepository _settingsRepo = SettingsRepository();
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

  // Separated Payment Method & Payment Status
  String _paymentMethod = 'Cash'; // Cash, Bank, Card
  _PaymentStatusOption _paymentStatusOption = _PaymentStatusOption.paid;
  double _partialPaidAmount = 0.0;

  // Customers
  List<Customer> _customers = [];
  Customer? _selectedCustomer;

  // Products, Variants, Compatibility & Business Context
  List<Product> _allProducts = [];
  List<Product> _filteredProducts = [];
  Map<int, List<SellableProductVariant>> _variantsMap = {};
  Map<int, List<DeviceModel>> _compatibilityMap = {};
  _BusinessKind _businessKind = _BusinessKind.merchandise;

  String _selectedCategoryFilter = 'All';
  bool _inStockOnly = false;
  bool _isCompactListView = false;

  // Status & Feedback
  bool _isLoading = true;
  bool _isProcessingSale = false;
  String? _loadError;
  String? _scannerFeedback;
  bool _scannerFeedbackIsError = false;
  final ValueNotifier<int> _cartSheetTick = ValueNotifier<int>(0);
  bool _isCompactCartSheetOpen = false;
  double _activeCartPanelWidth = 0.0;

  double _responsiveDialogWidth(double maxWidth) {
    final screenW = MediaQuery.sizeOf(context).width;
    final available = screenW - 48;
    if (available <= 260) return 260;
    return available < maxWidth ? available : maxWidth;
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _cartSheetTick.value++;
  }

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
    _cartSheetTick.dispose();
    super.dispose();
  }

  _BusinessKind _resolveBusinessKind(String? configuredType) {
    final raw = (configuredType != null && configuredType.trim().isNotEmpty)
        ? configuredType.trim().toLowerCase()
        : ShopProfileService().shopTagline.trim().toLowerCase();

    if (raw.contains('cloth') ||
        raw.contains('apparel') ||
        raw.contains('garment') ||
        raw.contains('fashion')) {
      return _BusinessKind.clothing;
    }
    if (raw.contains('showroom') || raw.contains('dealership')) {
      return _BusinessKind.showroom;
    }
    if (raw.contains('accessor') ||
        raw.contains('mobile') ||
        raw.contains('laptop') ||
        raw.contains('electronic')) {
      return _BusinessKind.accessories;
    }
    return _BusinessKind.merchandise;
  }

  /// Loads products, customers, variants, compatibility models, and business type
  /// from SQLite while preserving the active cart.
  Future<void> _loadInitialData({
    bool showFullLoader = false,
    bool requestScannerFocus = false,
  }) async {
    if (showFullLoader) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    } else {
      _loadError = null;
    }

    try {
      final results = await Future.wait<dynamic>([
        _productRepo.getAllProducts(),
        _customerRepo.getAllCustomers(),
        _compatRepo.getVariantsMapForAllProducts(),
        _compatRepo.getCompatibilityMapForAllProducts(),
        _settingsRepo.getSetting('business_type'),
      ]);

      if (!mounted) return;

      final products = results[0] as List<Product>;
      final customers = results[1] as List<Customer>;
      final variantsMap = results[2] as Map<int, List<SellableProductVariant>>;
      final compatMap = results[3] as Map<int, List<DeviceModel>>;
      final businessTypeRaw = results[4] as String?;

      // Re-sync selected customer reference
      Customer? syncedCustomer;
      if (_selectedCustomer?.id != null) {
        for (final c in customers) {
          if (c.id == _selectedCustomer!.id) {
            syncedCustomer = c;
            break;
          }
        }
      }

      // Sync active cart bounds with latest SQLite product & variant stock
      final productById = <int, Product>{
        for (final p in products)
          if (p.id != null) p.id!: p,
      };
      for (int i = 0; i < _cart.length; i++) {
        final item = _cart[i];
        final latest = productById[item.productId];
        if (latest == null) continue;

        SellableProductVariant? matchedVariant;
        if (item.variantId != null) {
          final pVariants = variantsMap[item.productId] ?? const [];
          for (final v in pVariants) {
            if (v.id == item.variantId) {
              matchedVariant = v;
              break;
            }
          }
        }

        final int latestStock = matchedVariant != null
            ? matchedVariant.stockQuantity
            : latest.currentQuantity;
        final double latestPrice = matchedVariant != null
            ? _variantSellingPrice(latest, matchedVariant)
            : latest.sellingPrice;
        final int clampedQty = latestStock > 0
            ? item.quantity.clamp(1, latestStock)
            : item.quantity;

        _cart[i] = item.copyWith(
          productName: latest.name,
          variantLabel: matchedVariant?.displaySummary ?? item.variantLabel,
          sku: matchedVariant?.sku ?? latest.sku,
          barcode: matchedVariant?.barcode ?? latest.barcode,
          unitPrice: latestPrice,
          buyingPrice: _variantBuyingPrice(latest, matchedVariant),
          unit: latest.unit,
          quantity: clampedQty,
          maxStock: latestStock,
        );
      }

      setState(() {
        _allProducts = products;
        _customers = customers;
        _selectedCustomer = syncedCustomer;
        _variantsMap = variantsMap;
        _compatibilityMap = compatMap;
        _businessKind = _resolveBusinessKind(businessTypeRaw);
        _isLoading = false;
      });
      _applyProductFilters();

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
  // Product, Variant & Dynamic Category Helpers
  // ---------------------------------------------------------------------------

  List<SellableProductVariant> _variantsForProduct(Product product) {
    if (product.id == null) return const [];
    return _variantsMap[product.id!] ?? const [];
  }

  int _effectiveStockForProduct(Product product) {
    final variants = _variantsForProduct(product);
    if (variants.isNotEmpty) {
      return variants.fold<int>(0, (sum, v) => sum + v.stockQuantity);
    }
    return product.currentQuantity;
  }

  double _variantSellingPrice(
    Product product,
    SellableProductVariant variant,
  ) {
    final price = product.sellingPrice + variant.priceAdjustment;
    return price > 0 ? price : 0.0;
  }

  double _variantBuyingPrice(Product product, SellableProductVariant? variant) {
    return CostingUtils.effectiveBuyingPrice(
      product: product,
      variant: variant,
    );
  }

  String _priceDisplayForProduct(Product product) {
    final variants = _variantsForProduct(product);
    if (variants.isEmpty) {
      return DashboardFormatters.currency(product.sellingPrice);
    }
    double minPrice = _variantSellingPrice(product, variants.first);
    double maxPrice = minPrice;
    for (final v in variants.skip(1)) {
      final p = _variantSellingPrice(product, v);
      if (p < minPrice) minPrice = p;
      if (p > maxPrice) maxPrice = p;
    }
    if ((maxPrice - minPrice).abs() < 0.01) {
      return DashboardFormatters.currency(minPrice);
    }
    return '${DashboardFormatters.currency(minPrice)} – ${DashboardFormatters.currency(maxPrice)}';
  }

  /// Dynamic categories loaded strictly from existing products (zero hardcoded names).
  List<String> get _categoryFilterChips {
    final seenLower = <String>{};
    final dynamicCategories = <String>[];
    bool hasUncategorized = false;

    for (final p in _allProducts) {
      final raw = p.category?.trim() ?? '';
      if (raw.isEmpty) {
        hasUncategorized = true;
      } else if (seenLower.add(raw.toLowerCase())) {
        dynamicCategories.add(raw);
      }
    }

    dynamicCategories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return [
      'All',
      ...dynamicCategories,
      if (hasUncategorized) 'Uncategorized',
    ];
  }

  /// Context-aware metadata snippet adapted to business type and only shown
  /// when relevant attributes actually exist on the product.
  String? _contextMetadataForProduct(Product product) {
    final specs = product.specifications;
    final parts = <String>[];

    switch (_businessKind) {
      case _BusinessKind.clothing:
        if (specs.size != null && specs.size!.trim().isNotEmpty) {
          parts.add('Size ${specs.size!.trim()}');
        }
        if (specs.color != null && specs.color!.trim().isNotEmpty) {
          parts.add(specs.color!.trim());
        }
        if (specs.material != null && specs.material!.trim().isNotEmpty) {
          parts.add(specs.material!.trim());
        }
        break;
      case _BusinessKind.accessories:
        final models = product.id != null
            ? (_compatibilityMap[product.id!] ?? const <DeviceModel>[])
            : const <DeviceModel>[];
        if (models.isNotEmpty) {
          parts.add(
            models.length == 1
                ? models.first.fullLabel
                : '${models.first.fullLabel} +${models.length - 1}',
          );
        }
        if (specs.connectorType != null &&
            specs.connectorType!.trim().isNotEmpty) {
          parts.add(specs.connectorType!.trim());
        }
        if (specs.wattage != null && specs.wattage!.trim().isNotEmpty) {
          parts.add(specs.wattage!.trim());
        }
        if (parts.isEmpty &&
            specs.color != null &&
            specs.color!.trim().isNotEmpty) {
          parts.add(specs.color!.trim());
        }
        break;
      case _BusinessKind.showroom:
        final entries = specs.nonEmptyEntries.entries.take(2);
        for (final e in entries) {
          parts.add('${e.key}: ${e.value}');
        }
        if (parts.isEmpty &&
            product.sku != null &&
            product.sku!.trim().isNotEmpty) {
          parts.add('SKU ${product.sku!.trim()}');
        }
        break;
      case _BusinessKind.merchandise:
        if (product.unit.trim().isNotEmpty &&
            product.unit.trim().toLowerCase() != 'pcs') {
          parts.add('Unit: ${product.unit.trim()}');
        }
        if (specs.capacity != null && specs.capacity!.trim().isNotEmpty) {
          parts.add(specs.capacity!.trim());
        }
        break;
    }

    if (parts.isEmpty) return null;
    return parts.take(2).join(' • ');
  }

  void _applyProductFilters() {
    final availableChips = _categoryFilterChips;
    if (!availableChips.contains(_selectedCategoryFilter)) {
      _selectedCategoryFilter = 'All';
    }

    final query = _searchController.text.trim().toLowerCase();
    final filtered = _allProducts.where((p) {
      final stock = _effectiveStockForProduct(p);
      if (_inStockOnly && stock <= 0) return false;

      if (_selectedCategoryFilter == 'Uncategorized') {
        if (p.category != null && p.category!.trim().isNotEmpty) return false;
      } else if (_selectedCategoryFilter != 'All') {
        if ((p.category?.trim().toLowerCase() ?? '') !=
            _selectedCategoryFilter.toLowerCase()) {
          return false;
        }
      }

      if (query.isEmpty) return true;

      final variants = _variantsForProduct(p);
      return p.name.toLowerCase().contains(query) ||
          (p.sku?.toLowerCase().contains(query) ?? false) ||
          (p.barcode?.toLowerCase().contains(query) ?? false) ||
          (p.brand?.toLowerCase().contains(query) ?? false) ||
          (p.category?.toLowerCase().contains(query) ?? false) ||
          variants.any(
            (v) =>
                v.variantLabel.toLowerCase().contains(query) ||
                v.displaySummary.toLowerCase().contains(query) ||
                (v.sku?.toLowerCase().contains(query) ?? false) ||
                (v.barcode?.toLowerCase().contains(query) ?? false),
          );
    }).toList();

    // Sort in-stock products before out-of-stock products for faster billing
    filtered.sort((a, b) {
      final aInStock = _effectiveStockForProduct(a) > 0 ? 0 : 1;
      final bInStock = _effectiveStockForProduct(b) > 0 ? 0 : 1;
      if (aInStock != bInStock) return aInStock.compareTo(bInStock);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    setState(() {
      _filteredProducts = filtered;
    });
  }

  // ---------------------------------------------------------------------------
  // Hardware Barcode / SKU Scanner (Supports Direct Variant Scan)
  // ---------------------------------------------------------------------------

  Future<void> _onBarcodeSubmitted(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;

    final lookup = await _productRepo.findProductAndVariantByCode(code);
    _barcodeScanController.clear();
    if (mounted) _barcodeFocus.requestFocus();

    if (lookup == null) {
      setState(() {
        _scannerFeedback = 'Barcode or SKU "$code" was not found.';
        _scannerFeedbackIsError = true;
      });
      _showToast('Barcode or SKU "$code" was not found.', isError: true);
      return;
    }

    // Prefer fresh DB product/variant snapshots so hardware barcode scans
    // never act on stale in-memory stock counts.
    final product = lookup.product;
    if (product.id != null) {
      final pIdx = _allProducts.indexWhere((p) => p.id == product.id);
      if (pIdx >= 0) {
        _allProducts[pIdx] = product;
      }
    }

    // Exact variant barcode/SKU scanned -> add that specific variant directly
    if (lookup.variant != null) {
      final resolvedVariant = lookup.variant!;
      if (product.id != null) {
        final existingList = _variantsMap[product.id!];
        if (existingList != null) {
          final idx = existingList.indexWhere((v) => v.id == resolvedVariant.id);
          if (idx >= 0) {
            existingList[idx] = resolvedVariant;
          }
        }
      }

      if (resolvedVariant.stockQuantity <= 0) {
        setState(() {
          _scannerFeedback =
              '"${product.name} (${resolvedVariant.displaySummary})" is out of stock.';
          _scannerFeedbackIsError = true;
        });
        _showToast('Scanned variant is out of stock.', isError: true);
        return;
      }

      final added = _addToCart(
        product,
        variant: resolvedVariant,
        silentToast: true,
      );
      if (added) {
        setState(() {
          _scannerFeedback =
              'Added "${product.name} (${resolvedVariant.displaySummary})".';
          _scannerFeedbackIsError = false;
        });
      }
      return;
    }

    // Parent product barcode/SKU scanned
    final variants = _variantsForProduct(product);
    if (variants.isNotEmpty) {
      final totalVariantStock = _effectiveStockForProduct(product);
      if (totalVariantStock <= 0) {
        setState(() {
          _scannerFeedback = '"${product.name}" is out of stock.';
          _scannerFeedbackIsError = true;
        });
        _showToast('"${product.name}" is out of stock.', isError: true);
        return;
      }
      if (mounted) {
        await _openVariantSelectionDialog(product, variants);
      }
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
  // Product Tap & Variant Selection Dialog
  // ---------------------------------------------------------------------------

  Future<void> _onProductTapped(Product product) async {
    final variants = _variantsForProduct(product);
    if (variants.isEmpty) {
      _addToCart(product);
      return;
    }

    final totalStock = _effectiveStockForProduct(product);
    if (totalStock <= 0) {
      _showToast('"${product.name}" is out of stock.', isError: true);
      return;
    }

    await _openVariantSelectionDialog(product, variants);
  }

  Future<void> _openVariantSelectionDialog(
    Product product,
    List<SellableProductVariant> variants, {
    int? replaceCartIndex,
  }) async {
    final searchCtrl = TextEditingController();
    final int? currentVariantId = replaceCartIndex != null
        ? _cart[replaceCartIndex].variantId
        : null;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final visible = variants.where((v) {
              if (q.isEmpty) return true;
              return v.variantLabel.toLowerCase().contains(q) ||
                  v.displaySummary.toLowerCase().contains(q) ||
                  (v.sku?.toLowerCase().contains(q) ?? false) ||
                  (v.barcode?.toLowerCase().contains(q) ?? false);
            }).toList();

            return Dialog(
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 20,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: _responsiveDialogWidth(480),
                  maxHeight: MediaQuery.sizeOf(context).height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Dark Navy Header
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 13, 10, 13),
                      decoration: const BoxDecoration(
                        color: AppColors.secondary,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(AppTheme.radiusLg),
                          topRight: Radius.circular(AppTheme.radiusLg),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  replaceCartIndex != null
                                      ? 'Change Variant'
                                      : 'Select Variant',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  product.brand?.trim().isNotEmpty == true
                                      ? '${product.name} • ${product.brand!.trim()}'
                                      : product.name,
                                  style: const TextStyle(
                                    color: AppColors.sidebarTextMuted,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(dialogCtx).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 19,
                            ),
                            tooltip: 'Close',
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),

                    if (variants.length > 5)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: TextField(
                          controller: searchCtrl,
                          onChanged: (_) => setDialogState(() {}),
                          style: const TextStyle(fontSize: 12.5),
                          decoration: const InputDecoration(
                            hintText: 'Filter variants by name, SKU, or barcode...',
                            prefixIcon: Icon(Icons.search_rounded, size: 17),
                            isDense: true,
                          ),
                        ),
                      ),

                    Flexible(
                      child: visible.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'No matching variants found.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(14),
                              itemCount: visible.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (ctx, idx) {
                                final v = visible[idx];
                                final finalPrice = _variantSellingPrice(
                                  product,
                                  v,
                                );
                                final int inCart = _cartQuantityForVariant(
                                  product.id,
                                  v.id,
                                );
                                final bool isCurrent =
                                    currentVariantId != null &&
                                    v.id == currentVariantId;
                                final bool outOfStock = v.stockQuantity <= 0;
                                final bool reachedLimit =
                                    replaceCartIndex == null &&
                                    !outOfStock &&
                                    inCart >= v.stockQuantity;
                                final bool canSelect =
                                    !outOfStock && !reachedLimit && !isCurrent;

                                final attrs = <String>[
                                  if (v.color != null &&
                                      v.color!.trim().isNotEmpty)
                                    v.color!.trim(),
                                  if (v.otherOption != null &&
                                      v.otherOption!.trim().isNotEmpty)
                                    v.otherOption!.trim(),
                                  if (v.connectorType != null &&
                                      v.connectorType!.trim().isNotEmpty)
                                    v.connectorType!.trim(),
                                  if (v.cableLength != null &&
                                      v.cableLength!.trim().isNotEmpty)
                                    v.cableLength!.trim(),
                                  if (v.wattage != null &&
                                      v.wattage!.trim().isNotEmpty)
                                    v.wattage!.trim(),
                                ];

                                final idParts = <String>[
                                  if (v.sku != null && v.sku!.trim().isNotEmpty)
                                    'SKU: ${v.sku!.trim()}',
                                  if (v.barcode != null &&
                                      v.barcode!.trim().isNotEmpty)
                                    'Barcode: ${v.barcode!.trim()}',
                                ];

                                return Opacity(
                                  opacity: outOfStock ? 0.55 : 1.0,
                                  child: Material(
                                    color: isCurrent
                                        ? AppColors.primaryLight
                                        : AppColors.surface,
                                    borderRadius: BorderRadius.circular(8),
                                    child: InkWell(
                                      onTap: canSelect
                                          ? () {
                                              Navigator.of(dialogCtx).pop();
                                              if (replaceCartIndex != null) {
                                                _replaceCartItemVariant(
                                                  replaceCartIndex,
                                                  product,
                                                  v,
                                                );
                                              } else {
                                                _addToCart(product, variant: v);
                                              }
                                            }
                                          : null,
                                      borderRadius: BorderRadius.circular(8),
                                      hoverColor: AppColors.surfaceHover,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: isCurrent
                                                ? AppColors.primary
                                                : AppColors.cardBorder,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          v.variantLabel,
                                                          style: const TextStyle(
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppColors
                                                                .textPrimary,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                      if (isCurrent) ...[
                                                        const SizedBox(
                                                          width: 6,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 1.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: AppColors
                                                                .primary,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  4,
                                                                ),
                                                          ),
                                                          child: const Text(
                                                            'Selected',
                                                            style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              color:
                                                                  Colors.white,
                                                            ),
                                                          ),
                                                        ),
                                                      ] else if (inCart >
                                                          0) ...[
                                                        const SizedBox(
                                                          width: 6,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 1.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: AppColors
                                                                .primaryLight,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  4,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            'In cart: $inCart',
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 10,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: AppColors
                                                                      .primaryDark,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  if (attrs.isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      attrs.join(' • '),
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                        color: AppColors
                                                            .textSecondary,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ],
                                                  if (idParts.isNotEmpty) ...[
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      idParts.join(' • '),
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        color:
                                                            AppColors.textMuted,
                                                        fontFeatures: [
                                                          FontFeature.tabularFigures(),
                                                        ],
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                  DashboardFormatters.currency(
                                                    finalPrice,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w800,
                                                    color: outOfStock
                                                        ? AppColors.textMuted
                                                        : AppColors.primaryDark,
                                                    fontFeatures: const [
                                                      FontFeature.tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: outOfStock
                                                        ? AppColors.dangerLight
                                                        : (reachedLimit
                                                              ? AppColors
                                                                    .warningLight
                                                              : AppColors
                                                                    .successLight),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    outOfStock
                                                        ? 'Out of Stock'
                                                        : (reachedLimit
                                                              ? 'Max in Cart'
                                                              : '${v.stockQuantity} ${product.unit} left'),
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: outOfStock
                                                          ? AppColors.danger
                                                          : (reachedLimit
                                                                ? AppColors
                                                                      .warning
                                                                : AppColors
                                                                      .success),
                                                      fontFeatures: const [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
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
                              },
                            ),
                    ),

                    const Divider(height: 1, color: AppColors.cardBorder),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.of(dialogCtx).pop(),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    searchCtrl.dispose();
  }

  // ---------------------------------------------------------------------------
  // Cart Operations & Variant-Aware Stock Validation
  // ---------------------------------------------------------------------------

  Product? _findProductById(int productId) {
    for (final p in _allProducts) {
      if (p.id == productId) return p;
    }
    return null;
  }

  SellableProductVariant? _findVariantById(int productId, int? variantId) {
    if (variantId == null) return null;
    final list = _variantsMap[productId];
    if (list == null) return null;
    for (final v in list) {
      if (v.id == variantId) return v;
    }
    return null;
  }

  int _maxStockForCartItem(CartItem item) {
    if (item.variantId != null) {
      final v = _findVariantById(item.productId, item.variantId);
      if (v != null) return v.stockQuantity;
    }
    return _findProductById(item.productId)?.currentQuantity ?? item.maxStock;
  }

  int _cartQuantityForProduct(int? productId) {
    if (productId == null) return 0;
    int sum = 0;
    for (final item in _cart) {
      if (item.productId == productId) sum += item.quantity;
    }
    return sum;
  }

  int _cartQuantityForVariant(int? productId, int? variantId) {
    if (productId == null) return 0;
    int sum = 0;
    for (final item in _cart) {
      if (item.productId == productId && item.variantId == variantId) {
        sum += item.quantity;
      }
    }
    return sum;
  }

  bool _addToCart(
    Product product, {
    SellableProductVariant? variant,
    bool silentToast = false,
  }) {
    if (product.id == null) return false;

    final int availableStock = variant != null
        ? variant.stockQuantity
        : product.currentQuantity;
    final double unitPrice = variant != null
        ? _variantSellingPrice(product, variant)
        : product.sellingPrice;
    final String? variantLabel = variant?.displaySummary;
    final String displayLabel = variantLabel != null
        ? '${product.name} ($variantLabel)'
        : product.name;

    if (availableStock <= 0) {
      _showToast(
        '"$displayLabel" is out of stock and cannot be added.',
        isError: true,
      );
      return false;
    }

    final existingIndex = _cart.indexWhere(
      (item) => item.productId == product.id && item.variantId == variant?.id,
    );

    if (existingIndex >= 0) {
      if (_cart[existingIndex].quantity >= availableStock) {
        _showToast(
          'Stock limit reached for "$displayLabel" ($availableStock ${product.unit} available).',
          isError: true,
        );
        return false;
      }
      setState(() {
        _cart[existingIndex] = _cart[existingIndex].copyWith(
          quantity: _cart[existingIndex].quantity + 1,
          maxStock: availableStock,
          unitPrice: unitPrice,
          buyingPrice: _variantBuyingPrice(product, variant),
        );
      });
      if (!silentToast) {
        _showToast(
          '"$displayLabel" quantity updated to ${_cart[existingIndex].quantity}.',
        );
      }
      return true;
    }

    setState(() {
      _cart.add(
        CartItem(
          productId: product.id!,
          variantId: variant?.id,
          variantLabel: variantLabel,
          productName: product.name,
          sku: variant?.sku ?? product.sku,
          barcode: variant?.barcode ?? product.barcode,
          unitPrice: unitPrice,
          buyingPrice: _variantBuyingPrice(product, variant),
          unit: product.unit,
          quantity: 1,
          maxStock: availableStock,
        ),
      );
    });
    if (!silentToast) {
      _showToast('Added "$displayLabel" to cart.');
    }
    return true;
  }

  void _replaceCartItemVariant(
    int cartIndex,
    Product product,
    SellableProductVariant newVariant,
  ) {
    if (newVariant.stockQuantity <= 0) {
      _showToast('Selected variant is out of stock.', isError: true);
      return;
    }

    final existing = _cart[cartIndex];
    final duplicateIndex = _cart.indexWhere(
      (i) => i.productId == product.id && i.variantId == newVariant.id,
    );

    setState(() {
      if (duplicateIndex >= 0 && duplicateIndex != cartIndex) {
        final combinedQty = (_cart[duplicateIndex].quantity + existing.quantity)
            .clamp(1, newVariant.stockQuantity);
        _cart[duplicateIndex] = _cart[duplicateIndex].copyWith(
          quantity: combinedQty,
          maxStock: newVariant.stockQuantity,
          unitPrice: _variantSellingPrice(product, newVariant),
          buyingPrice: _variantBuyingPrice(product, newVariant),
        );
        _cart.removeAt(cartIndex);
      } else {
        final clampedQty = existing.quantity.clamp(1, newVariant.stockQuantity);
        _cart[cartIndex] = existing.copyWith(
          variantId: newVariant.id,
          variantLabel: newVariant.displaySummary,
          sku: newVariant.sku ?? product.sku,
          barcode: newVariant.barcode ?? product.barcode,
          unitPrice: _variantSellingPrice(product, newVariant),
          buyingPrice: _variantBuyingPrice(product, newVariant),
          quantity: clampedQty,
          maxStock: newVariant.stockQuantity,
        );
      }
    });
    _showToast('Updated variant to "${newVariant.displaySummary}".');
  }

  void _incrementCartItem(int index) {
    final item = _cart[index];
    final maxStock = _maxStockForCartItem(item);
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
    final maxStock = _maxStockForCartItem(item);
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
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
              ),
              title: Text(
                'Update Quantity',
                style: AppTheme.cardTitleStyle.copyWith(fontSize: 15),
              ),
              content: SizedBox(
                width: _responsiveDialogWidth(320),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayName,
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
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onSubmitted: (_) => submit(),
                        decoration: InputDecoration(
                          labelText: 'Quantity (${item.unit})',
                          errorText: errorText,
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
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
      _paymentStatusOption = _PaymentStatusOption.paid;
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
      items: _cart.map((i) => i.copyWith()).toList(),
      customer: _selectedCustomer,
      discountInput: _discountInput,
      discountMode: _discountMode,
      taxPercent: _taxPercent,
      paymentMethod: _paymentMethod,
      paymentStatusOption: _paymentStatusOption,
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
      final latestById = {
        for (final p in _allProducts)
          if (p.id != null) p.id!: p,
      };
      final refreshedItems = held.items.map((item) {
        final latest = latestById[item.productId];
        if (latest == null) return item;
        SellableProductVariant? matchedVariant;
        if (item.variantId != null) {
          for (final v in (_variantsMap[item.productId] ?? const [])) {
            if (v.id == item.variantId) {
              matchedVariant = v;
              break;
            }
          }
        }
        return item.copyWith(
          buyingPrice: _variantBuyingPrice(latest, matchedVariant),
          maxStock: matchedVariant?.stockQuantity ?? latest.currentQuantity,
        );
      }).toList();
      _cart
        ..clear()
        ..addAll(refreshedItems);
      _selectedCustomer = held.customer;
      _discountInput = held.discountInput;
      _discountMode = held.discountMode;
      _taxPercent = held.taxPercent;
      _paymentMethod = held.paymentMethod;
      _paymentStatusOption = held.paymentStatusOption;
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
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          title: const Text('Held Sales', style: AppTheme.cardTitleStyle),
          content: SizedBox(
            width: _responsiveDialogWidth(440),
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
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(context).height * 0.50)
                          .clamp(180.0, 340.0),
                    ),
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
  // Accounting Calculations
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
    switch (_paymentStatusOption) {
      case _PaymentStatusOption.paid:
        return netTotal;
      case _PaymentStatusOption.unpaid:
        return 0.0;
      case _PaymentStatusOption.partial:
        return _partialPaidAmount.clamp(0.0, netTotal);
    }
  }

  double _effectiveRemainingDue() {
    final rem = _calculateNetTotal() - _effectivePaidAmount();
    return rem > 0 ? rem : 0.0;
  }

  String _paymentStatusDisplayLabel() {
    switch (_paymentStatusOption) {
      case _PaymentStatusOption.paid:
        return 'Paid';
      case _PaymentStatusOption.partial:
        return 'Partially Paid';
      case _PaymentStatusOption.unpaid:
        return 'Unpaid';
    }
  }

  String _paymentMethodDisplayLabel(String method) {
    if (method == 'Bank') return 'Bank Transfer';
    return method;
  }

  String? _validateCheckout() {
    if (_cart.isEmpty) return null;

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

    // Stock verification against latest loaded product & variant stock
    for (final item in _cart) {
      final maxStock = _maxStockForCartItem(item);
      if (maxStock <= 0) {
        return '"${item.displayName}" is out of stock. Remove it to proceed.';
      }
      if (item.quantity > maxStock) {
        return '"${item.displayName}" exceeds available stock ($maxStock ${item.unit}).';
      }
    }

    final netTotal = _calculateNetTotal();
    if (_paymentStatusOption == _PaymentStatusOption.unpaid &&
        _selectedCustomer == null) {
      return 'Select or add a customer to record an unpaid credit sale.';
    }

    if (_paymentStatusOption == _PaymentStatusOption.partial) {
      if (_selectedCustomer == null) {
        return 'Select or add a customer for partial payment tracking.';
      }
      if (_partialPaidAmount <= 0) {
        return 'Enter an amount paid greater than 0, or mark as Unpaid.';
      }
      if (_partialPaidAmount >= netTotal) {
        return 'Amount paid covers the full total. Select Paid instead.';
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
    final due = _effectiveRemainingDue();

    // Preserve DB paymentStatus conventions ('Paid', 'Partial', 'Udhaar')
    // so Sales, Reports, and Customer Balance screens stay 100% compatible.
    String dbPaymentStatus = 'Paid';
    if (due >= netTotal && netTotal > 0) {
      dbPaymentStatus = 'Udhaar';
    } else if (due > 0) {
      dbPaymentStatus = 'Partial';
    }

    final sale = Sale(
      invoiceNo: invoiceNumber,
      customerId: _selectedCustomer?.id,
      productId: _cart.first.productId,
      productName: _cart.length == 1
          ? _cart.first.displayName
          : '${_cart.first.displayName} +${_cart.length - 1} items',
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
      paymentStatus: dbPaymentStatus,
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
    if (_isProcessingSale) return;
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

      final saleId = await _saleRepo.addSale(
        sale,
        requireVariantForVariantProducts: true,
      );
      sale.id = saleId;

      if (!mounted) return;
      _clearCart();
      await _loadInitialData(requestScannerFocus: false);
      if (!mounted) return;
      if (_isCompactCartSheetOpen && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showCheckoutSuccessDialog(sale);
    } on InsufficientStockException catch (e) {
      // Refresh live catalog and cart maxStock so cashier sees exact remaining
      // stock and can adjust quantities without losing the cart.
      await _loadInitialData(showFullLoader: false, requestScannerFocus: false);
      if (!mounted) return;
      _showToast(e.message, isError: true);
    } catch (e) {
      final cleanMsg = e
          .toString()
          .replaceFirst('Bad state: ', '')
          .replaceFirst('Invalid argument(s): ', '');
      _showToast('Checkout failed: $cleanMsg', isError: true);
    } finally {
      if (mounted) {
        setState(() => _isProcessingSale = false);
      }
    }
  }

  void _showCheckoutSuccessDialog(Sale sale) {
    final statusLabel = sale.dueAmount <= 0
        ? 'Paid'
        : (sale.paidAmount > 0 ? 'Partially Paid' : 'Unpaid');

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          contentPadding: const EdgeInsets.all(20),
          content: SizedBox(
            width: _responsiveDialogWidth(380),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      color: AppColors.successLight,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Sale Completed',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Invoice ${sale.invoiceNo} saved successfully.',
                    textAlign: TextAlign.center,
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
                        _summaryDialogRow(
                          'Payment Method',
                          _paymentMethodDisplayLabel(sale.paymentMethod),
                        ),
                        const SizedBox(height: 5),
                        _summaryDialogRow('Payment Status', statusLabel),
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
                            'Remaining Due',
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
                        elevation: 0,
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
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isBold ? 13 : 12.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Customer Search, Select & Duplicate-Safe Registration Dialogs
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
                  (c.phone?.toLowerCase().contains(q) ?? false) ||
                  (c.address?.toLowerCase().contains(q) ?? false);
            }).toList();

            return AlertDialog(
              backgroundColor: AppColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                side: const BorderSide(color: AppColors.cardBorder),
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
                width: _responsiveDialogWidth(440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search customer by name, phone, or area...',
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
                      constraints: BoxConstraints(
                        maxHeight: (MediaQuery.sizeOf(context).height * 0.45)
                            .clamp(170.0, 320.0),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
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
                              'Default counter sale',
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

  Customer? _findDuplicateCustomer(String name, String phone) {
    final normName = name.trim().toLowerCase();
    final normPhone = phone.replaceAll(RegExp(r'\D'), '');

    for (final c in _customers) {
      final existingPhone = (c.phone ?? '').replaceAll(RegExp(r'\D'), '');
      if (normPhone.isNotEmpty &&
          existingPhone.isNotEmpty &&
          normPhone == existingPhone) {
        return c;
      }
      if (c.name.trim().toLowerCase() == normName &&
          (normPhone.isEmpty || existingPhone.isEmpty)) {
        return c;
      }
    }
    return null;
  }

  void _openAddNewCustomerDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    String? nameError;
    Customer? duplicateMatch;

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
              width: _responsiveDialogWidth(350),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    onChanged: (_) {
                      if (nameError != null || duplicateMatch != null) {
                        setDialogState(() {
                          nameError = null;
                          duplicateMatch = null;
                        });
                      }
                    },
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
                    onChanged: (_) {
                      if (duplicateMatch != null) {
                        setDialogState(() => duplicateMatch = null);
                      }
                    },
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
                  if (duplicateMatch != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.warningLight,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Customer "${duplicateMatch!.name}" already exists.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () {
                              setState(
                                () => _selectedCustomer = duplicateMatch,
                              );
                              Navigator.pop(ctx);
                              _showToast(
                                'Selected existing customer "${duplicateMatch!.name}".',
                              );
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Select',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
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
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) {
                    setDialogState(
                      () => nameError = 'Customer name is required.',
                    );
                    return;
                  }

                  final existing = _findDuplicateCustomer(
                    name,
                    phoneCtrl.text.trim(),
                  );
                  if (existing != null) {
                    setDialogState(() => duplicateMatch = existing);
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
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 20,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: AppColors.cardBorder),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: _responsiveDialogWidth(340),
              maxHeight: MediaQuery.sizeOf(context).height * 0.80,
            ),
            child: SingleChildScrollView(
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
                          const Divider(
                            height: 1,
                            color: AppColors.surfaceSubtle,
                          ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
          ),
        );
      },
    );
  }

  void _showToast(String msg, {bool isError = false}) {
    if (!mounted) return;
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double cartClearance = _activeCartPanelWidth > 0
        ? _activeCartPanelWidth
        : (screenWidth >= 840
              ? (screenWidth * 0.39).clamp(352.0, 456.0)
              : 0.0);
    final bool clearRightCartPanel =
        cartClearance > 0 && (screenWidth - cartClearance - 32.0) >= 240.0;
    final EdgeInsetsGeometry snackBarMargin = clearRightCartPanel
        ? EdgeInsets.fromLTRB(16, 0, cartClearance + 16.0, 12)
        : const EdgeInsets.fromLTRB(12, 0, 12, 12);

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.danger : AppColors.secondary,
        duration: const Duration(milliseconds: 1800),
        behavior: SnackBarBehavior.floating,
        margin: snackBarMargin,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build Root Layout + Desktop Shortcuts
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final bool isDarkMobileAppBar = MediaQuery.sizeOf(context).width < 900;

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
                icon: Icon(
                  Icons.pause_circle_outline_rounded,
                  size: 16,
                  color: isDarkMobileAppBar
                      ? AppColors.accent
                      : AppColors.warning,
                ),
                label: Text('Held (${_heldSales.length})'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDarkMobileAppBar
                      ? Colors.white
                      : AppColors.textPrimary,
                  side: BorderSide(
                    color: isDarkMobileAppBar
                        ? Colors.white.withValues(alpha: 0.32)
                        : AppColors.cardBorder,
                  ),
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
              icon: Icon(
                Icons.keyboard_outlined,
                size: 19,
                color: isDarkMobileAppBar
                    ? Colors.white.withValues(alpha: 0.9)
                    : AppColors.textSecondary,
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
                    final bool twoPanel = constraints.maxWidth >= 840;
                    if (twoPanel) {
                      final double cartWidth = (constraints.maxWidth * 0.39)
                          .clamp(352.0, 456.0);
                      _activeCartPanelWidth = cartWidth;
                      return Row(
                        children: [
                          Expanded(child: _buildProductsPanel()),
                          const VerticalDivider(
                            width: 1,
                            color: AppColors.cardBorder,
                          ),
                          SizedBox(width: cartWidth, child: _buildCartPanel()),
                        ],
                      );
                    }
                    _activeCartPanelWidth = 0.0;

                    // Responsive single-panel layout for narrow desktop, tablet & mobile
                    final int totalUnits = _cart.fold<int>(
                      0,
                      (sum, i) => sum + i.quantity,
                    );
                    final double netTotal = _calculateNetTotal();
                    return Column(
                      children: [
                        Expanded(child: _buildProductsPanel()),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            border: Border(
                              top: BorderSide(color: AppColors.cardBorder),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x0D0F172A),
                                blurRadius: 8,
                                offset: Offset(0, -2),
                              ),
                            ],
                          ),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _cart.isEmpty
                                            ? 'Billing Cart is empty'
                                            : '${_cart.length} item${_cart.length == 1 ? '' : 's'} • $totalUnits unit${totalUnits == 1 ? '' : 's'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        DashboardFormatters.currency(
                                          netTotal,
                                          showDecimals: true,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.primaryDark,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton.icon(
                                  onPressed: _showCompactCartBottomSheet,
                                  icon: const Icon(
                                    Icons.shopping_cart_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    _cart.isEmpty
                                        ? 'Open Cart'
                                        : 'Checkout (${_cart.length})',
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    minimumSize: const Size(0, 38),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Left Panel: Scanner, Search, Dynamic Category Filters & Product Grid / List
  // ---------------------------------------------------------------------------

  Widget _buildProductsPanel() {
    final chips = _categoryFilterChips;
    final inStockTotal = _allProducts
        .where((p) => _effectiveStockForProduct(p) > 0)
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
                        hintText: 'Scan barcode or enter SKU',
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
                        hintText: 'Search products, SKU, brand, or variant',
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

                    if (constraints.maxWidth >= 520) {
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

                // Dynamic Category Filter Bar + View Controls (Responsive)
                LayoutBuilder(
                  builder: (context, filterConstraints) {
                    final categoryStrip = SizedBox(
                      height: 30,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: chips.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) =>
                            _buildCategoryChip(chips[idx]),
                      ),
                    );

                    final inStockToggle = InkWell(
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
                    );

                    final viewModeToggle = Container(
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
                            tooltip: 'List View',
                            active: _isCompactListView,
                            onTap: () =>
                                setState(() => _isCompactListView = true),
                          ),
                        ],
                      ),
                    );

                    if (filterConstraints.maxWidth >= 480) {
                      return Row(
                        children: [
                          Expanded(child: categoryStrip),
                          const SizedBox(width: 8),
                          inStockToggle,
                          const SizedBox(width: 6),
                          viewModeToggle,
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        categoryStrip,
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [inStockToggle, viewModeToggle],
                        ),
                      ],
                    );
                  },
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
              children: [
                Expanded(
                  child: Text(
                    'Showing ${_filteredProducts.length} of ${_allProducts.length} product${_allProducts.length == 1 ? '' : 's'} ($inStockTotal in stock)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (_searchController.text.isNotEmpty ||
                    _selectedCategoryFilter != 'All' ||
                    _inStockOnly) ...[
                  const SizedBox(width: 8),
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
              ],
            ),
          ),

          // Products Grid / List Area (Responsive Columns)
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
                : LayoutBuilder(
                    builder: (context, gridConstraints) {
                      final double w = gridConstraints.maxWidth;
                      final int columns = w < 380
                          ? 1
                          : (w < 580
                                ? 2
                                : (w < 820 ? 3 : (w < 1080 ? 4 : 5)));
                      final double cardHeight = columns == 1 ? 148 : 176;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisExtent: cardHeight,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemCount: _filteredProducts.length,
                        itemBuilder: (context, idx) =>
                            _buildProductCard(_filteredProducts[idx]),
                      );
                    },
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
      title = 'No products available';
      subtitle = 'Add products in the Products section to start billing.';
    } else if (_inStockOnly && inStockTotal == 0) {
      title = 'No products in stock';
      subtitle = 'All catalog items currently have zero available stock.';
    } else {
      title = 'No matching products';
      subtitle = 'Try a different keyword, SKU, brand, or category.';
    }

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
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
    final int stock = _effectiveStockForProduct(product);
    final bool isOut = stock <= 0;
    final bool isLow = !isOut && stock < product.minStockLevel;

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
        ? 'Low • $stock ${product.unit}'
        : '$stock ${product.unit}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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
    final variants = _variantsForProduct(product);
    final int stock = _effectiveStockForProduct(product);
    final bool isOut = stock <= 0;
    final int inCartQty = _cartQuantityForProduct(product.id);
    final String brandText = (product.brand?.trim().isNotEmpty ?? false)
        ? product.brand!.trim()
        : '';
    final String? contextMeta = _contextMetadataForProduct(product);

    return Opacity(
      opacity: isOut ? 0.65 : 1.0,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: InkWell(
          onTap: () => _onProductTapped(product),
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
                // Top Row: Stock + Variant count / In-cart badge
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: _buildStockBadge(product)),
                    const SizedBox(width: 6),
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
                      )
                    else if (variants.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primaryLight,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: AppColors.accentSoft,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          '${variants.length} Variant${variants.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 8),

                // Middle: Thumbnail + Name + Brand + Relevant Context Meta
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildProductThumbnail(product, size: 40),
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
                                height: 1.22,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (brandText.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                brandText,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            if (contextMeta != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                contextMeta,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const Divider(height: 10, color: AppColors.cardBorder),

                // Footer: Selling Price + Add/Select
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _priceDisplayForProduct(product),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: isOut
                              ? AppColors.textMuted
                              : AppColors.primaryDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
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
                            isOut
                                ? Icons.block_rounded
                                : (variants.isNotEmpty
                                      ? Icons.tune_rounded
                                      : Icons.add_rounded),
                            size: 13,
                            color: isOut
                                ? AppColors.textMuted
                                : AppColors.primaryDark,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            isOut
                                ? 'Out'
                                : (variants.isNotEmpty ? 'Select' : 'Add'),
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
    final variants = _variantsForProduct(product);
    final int stock = _effectiveStockForProduct(product);
    final bool isOut = stock <= 0;
    final int inCartQty = _cartQuantityForProduct(product.id);
    final String brandText = (product.brand?.trim().isNotEmpty ?? false)
        ? product.brand!.trim()
        : '';
    final String? contextMeta = _contextMetadataForProduct(product);
    final subParts = <String>[
      if (brandText.isNotEmpty) brandText,
      if (contextMeta != null) contextMeta,
      if (variants.isNotEmpty)
        '${variants.length} Variant${variants.length == 1 ? '' : 's'}',
    ];

    return Opacity(
      opacity: isOut ? 0.65 : 1.0,
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: InkWell(
          onTap: () => _onProductTapped(product),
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
            child: LayoutBuilder(
              builder: (context, rowConstraints) {
                final bool narrowRow = rowConstraints.maxWidth < 430;
                final priceWidget = Text(
                  _priceDisplayForProduct(product),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isOut ? AppColors.textMuted : AppColors.primaryDark,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
                final actionIcon = Icon(
                  isOut
                      ? Icons.block_rounded
                      : (variants.isNotEmpty
                            ? Icons.tune_rounded
                            : Icons.add_circle_outline_rounded),
                  size: 18,
                  color: isOut ? AppColors.textMuted : AppColors.primary,
                );
                final inCartPill = inCartQty > 0
                    ? Container(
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
                      )
                    : null;

                if (narrowRow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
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
                                if (subParts.isNotEmpty)
                                  Text(
                                    subParts.join(' • '),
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
                          actionIcon,
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Flexible(child: _buildStockBadge(product)),
                          if (inCartPill != null) ...[
                            const SizedBox(width: 6),
                            inCartPill,
                          ],
                          const SizedBox(width: 8),
                          const Spacer(),
                          Flexible(child: priceWidget),
                        ],
                      ),
                    ],
                  );
                }

                return Row(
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
                          if (subParts.isNotEmpty)
                            Text(
                              subParts.join(' • '),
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
                    if (inCartPill != null) ...[
                      const SizedBox(width: 6),
                      inCartPill,
                    ],
                    const SizedBox(width: 12),
                    priceWidget,
                    const SizedBox(width: 8),
                    actionIcon,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Right Panel: Customer Selection, Billing Cart, Payment & Checkout
  // ---------------------------------------------------------------------------

  Widget _buildCartPanel() {
    final subtotal = _calculateSubtotal();
    final appliedDiscount = _calculateDiscountAmount();
    final tax = _calculateTax();
    final netTotal = _calculateNetTotal();
    final paidAmount = _effectivePaidAmount();
    final remainingDue = _effectiveRemainingDue();
    final totalUnits = _cart.fold<int>(0, (sum, i) => sum + i.quantity);
    final validationError = _validateCheckout();

    return Container(
      color: AppColors.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double panelWidth = constraints.maxWidth;
          final double panelHeight = constraints.maxHeight;
          final bool compactToolbar = panelWidth < 385;
          final bool compactCartRow = panelWidth < 385;
          final bool shortViewport =
              panelHeight.isFinite && panelHeight < 600;

          final toolbar = Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            color: AppColors.surface,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Billing Cart',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Container(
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_cart.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: 'Hold Sale (F8)',
                        child: InkWell(
                          onTap: _holdCurrentSale,
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.pause_circle_outline_rounded,
                                  size: 15,
                                  color: AppColors.textSecondary,
                                ),
                                if (!compactToolbar) ...[
                                  const SizedBox(width: 3),
                                  const Text(
                                    'Hold',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Tooltip(
                        message: 'Preview Receipt',
                        child: InkWell(
                          onTap: _openDraftReceiptPreview,
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 15,
                                  color: AppColors.primaryDark,
                                ),
                                if (!compactToolbar) ...[
                                  const SizedBox(width: 3),
                                  const Text(
                                    'Preview',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Tooltip(
                        message: 'Clear Cart',
                        child: InkWell(
                          onTap: () => _clearCart(),
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 15,
                                  color: AppColors.danger,
                                ),
                                if (!compactToolbar) ...[
                                  const SizedBox(width: 2),
                                  const Text(
                                    'Clear',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.danger,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          );

          final emptyCartWidget = Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: const Icon(
                      Icons.shopping_cart_outlined,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Cart is empty',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Scan a barcode or select a product to add it to the bill.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );

          final checkoutSection = _buildCheckoutSection(
            panelWidth: panelWidth,
            subtotal: subtotal,
            appliedDiscount: appliedDiscount,
            tax: tax,
            netTotal: netTotal,
            paidAmount: paidAmount,
            remainingDue: remainingDue,
            validationError: validationError,
          );

          // On short desktop/split windows, scroll the entire cart panel smoothly
          // so the checkout controls never overflow vertically.
          if (shortViewport) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildCustomerHeader(),
                  const Divider(height: 1, color: AppColors.cardBorder),
                  toolbar,
                  const Divider(height: 1, color: AppColors.cardBorder),
                  if (_cart.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: emptyCartWidget,
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      itemCount: _cart.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 12,
                        color: AppColors.cardBorder,
                      ),
                      itemBuilder: (context, idx) =>
                          _buildCartRow(idx, compact: compactCartRow),
                    ),
                  const Divider(height: 1, color: AppColors.cardBorder),
                  checkoutSection,
                ],
              ),
            );
          }

          return Column(
            children: [
              // 1. Customer Selection Header
              _buildCustomerHeader(),

              const Divider(height: 1, color: AppColors.cardBorder),

              // 2. Cart Toolbar
              toolbar,

              const Divider(height: 1, color: AppColors.cardBorder),

              // 3. Scrollable Cart List
              Expanded(
                child: _cart.isEmpty
                    ? emptyCartWidget
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        itemCount: _cart.length,
                        separatorBuilder: (_, __) => const Divider(
                          height: 12,
                          color: AppColors.cardBorder,
                        ),
                        itemBuilder: (context, idx) =>
                            _buildCartRow(idx, compact: compactCartRow),
                      ),
              ),

              const Divider(height: 1, color: AppColors.cardBorder),

              // 4. Bottom Payment & Checkout Section (capped to avoid overflow)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: panelHeight.isFinite
                      ? panelHeight * 0.58
                      : double.infinity,
                ),
                child: SingleChildScrollView(child: checkoutSection),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCustomerHeader() {
    final customer = _selectedCustomer;
    final hasDue = customer != null && customer.outstandingBalance > 0;
    final needsCustomer = _paymentStatusOption != _PaymentStatusOption.paid;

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
                        color: needsCustomer && customer == null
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
                                    ? 'Click or press F4 to select customer'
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
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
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
                        : 'Balance: ${DashboardFormatters.currency(0)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: hasDue ? AppColors.danger : AppColors.success,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (customer.address != null &&
                    customer.address!.trim().isNotEmpty)
                  Text(
                    customer.address!.trim(),
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCartRow(int idx, {bool compact = false}) {
    final item = _cart[idx];
    final prod = _findProductById(item.productId);
    final variants = prod != null ? _variantsForProduct(prod) : const [];
    final bool canChangeVariant = prod != null && variants.length > 1;
    final int maxStock = _maxStockForCartItem(item);
    final bool atLimit = item.quantity >= maxStock;

    final variantRow =
        (item.variantLabel != null && item.variantLabel!.trim().isNotEmpty)
        ? Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item.variantLabel!.trim(),
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (canChangeVariant) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => _openVariantSelectionDialog(
                      prod,
                      List<SellableProductVariant>.from(variants),
                      replaceCartIndex: idx,
                    ),
                    borderRadius: BorderRadius.circular(4),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                      child: Text(
                        'Change',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          )
        : null;

    final skuPriceText = Text(
      '${item.sku != null && item.sku!.trim().isNotEmpty ? 'SKU: ${item.sku!.trim()} • ' : ''}${DashboardFormatters.currency(item.unitPrice)} / ${item.unit}',
      style: const TextStyle(
        fontSize: 11,
        color: AppColors.textSecondary,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    final qtyStepper = Container(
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
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Icon(
                Icons.add_rounded,
                size: 14,
                color: atLimit ? AppColors.textMuted : AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    );

    final lineTotalWidget = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 64, maxWidth: 96),
      child: Align(
        alignment: Alignment.centerRight,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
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
      ),
    );

    final removeButton = IconButton(
      tooltip: 'Remove item',
      icon: const Icon(
        Icons.close_rounded,
        size: 16,
        color: AppColors.textMuted,
      ),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      onPressed: () => _removeCartItem(idx),
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                    if (variantRow != null) variantRow,
                  ],
                ),
              ),
              const SizedBox(width: 4),
              removeButton,
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: skuPriceText),
              const SizedBox(width: 8),
              qtyStepper,
              const SizedBox(width: 8),
              lineTotalWidget,
            ],
          ),
        ],
      );
    }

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
              if (variantRow != null) variantRow,
              const SizedBox(height: 2),
              skuPriceText,
            ],
          ),
        ),
        const SizedBox(width: 8),
        qtyStepper,
        const SizedBox(width: 8),
        lineTotalWidget,
        const SizedBox(width: 4),
        removeButton,
      ],
    );
  }

  Widget _buildCheckoutSection({
    required double panelWidth,
    required double subtotal,
    required double appliedDiscount,
    required double tax,
    required double netTotal,
    required double paidAmount,
    required double remainingDue,
    required String? validationError,
  }) {
    final bool stackInputs = panelWidth < 310;
    final bool needsCustomer =
        _paymentStatusOption != _PaymentStatusOption.paid;
    final double? projectedBalance =
        (_selectedCustomer != null && needsCustomer && remainingDue > 0)
        ? _selectedCustomer!.outstandingBalance + remainingDue
        : null;

    final Color statusColor = switch (_paymentStatusOption) {
      _PaymentStatusOption.paid => AppColors.success,
      _PaymentStatusOption.partial => AppColors.warning,
      _PaymentStatusOption.unpaid => AppColors.danger,
    };
    final Color statusBg = switch (_paymentStatusOption) {
      _PaymentStatusOption.paid => AppColors.successLight,
      _PaymentStatusOption.partial => AppColors.warningLight,
      _PaymentStatusOption.unpaid => AppColors.dangerLight,
    };

    final discountField = TextField(
      controller: _discountController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                _discountModeChip(AppStrings.currency, _DiscountMode.fixed),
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
    );

    final taxField = TextField(
      controller: _taxController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      onChanged: (val) {
        setState(() {
          _taxPercent = double.tryParse(val.trim()) ?? 0.0;
        });
      },
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      color: AppColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Discount & Tax / GST (Responsive)
          if (stackInputs) ...[
            discountField,
            const SizedBox(height: 8),
            taxField,
          ] else
            Row(
              children: [
                Expanded(flex: 6, child: discountField),
                const SizedBox(width: 8),
                Expanded(flex: 4, child: taxField),
              ],
            ),

          const SizedBox(height: 9),

          // Payment Method Row (Cash | Bank Transfer | Card)
          const Text(
            'Payment Method',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Builder(
            builder: (_) {
              const methods = <({String value, String label})>[
                (value: 'Cash', label: 'Cash'),
                (value: 'Bank', label: 'Bank Transfer'),
                (value: 'Card', label: 'Card'),
              ];
              return Row(
                children: [
                  for (int i = 0; i < methods.length; i++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: i == methods.length - 1 ? 0 : 6,
                        ),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _paymentMethod = methods[i].value),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6.5,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _paymentMethod == methods[i].value
                                  ? AppColors.secondary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                              border: Border.all(
                                color: _paymentMethod == methods[i].value
                                    ? AppColors.secondary
                                    : AppColors.cardBorder,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                methods[i].label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: _paymentMethod == methods[i].value
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: _paymentMethod == methods[i].value
                                      ? Colors.white
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),

          const SizedBox(height: 8),

          // Payment Status Row (Paid | Partially Paid | Unpaid)
          const Text(
            'Payment Status',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Builder(
            builder: (_) {
              const statuses =
                  <({_PaymentStatusOption option, String label})>[
                (option: _PaymentStatusOption.paid, label: 'Paid'),
                (option: _PaymentStatusOption.partial, label: 'Partially Paid'),
                (option: _PaymentStatusOption.unpaid, label: 'Unpaid'),
              ];
              return Row(
                children: [
                  for (int i = 0; i < statuses.length; i++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: i == statuses.length - 1 ? 0 : 6,
                        ),
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _paymentStatusOption = statuses[i].option;
                              if (statuses[i].option !=
                                  _PaymentStatusOption.partial) {
                                _partialPaidAmount = 0.0;
                                _paidAmountController.clear();
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusSm,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 6.5,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _paymentStatusOption == statuses[i].option
                                  ? AppColors.primary
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                              border: Border.all(
                                color:
                                    _paymentStatusOption == statuses[i].option
                                        ? AppColors.primary
                                        : AppColors.cardBorder,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                statuses[i].label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight:
                                      _paymentStatusOption == statuses[i].option
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                  color:
                                      _paymentStatusOption == statuses[i].option
                                          ? Colors.white
                                          : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),

          // Conditional Amount Paid input for Partially Paid
          if (_paymentStatusOption == _PaymentStatusOption.partial) ...[
            const SizedBox(height: 8),
            Builder(
              builder: (_) {
                final paidField = TextField(
                  controller: _paidAmountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: _decimalInputFormatters,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryDark,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount Paid (${AppStrings.currency})',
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
                );

                final dueBox = Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: stackInputs
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'Remaining Due',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.danger,
                        ),
                      ),
                      Text(
                        DashboardFormatters.currency(remainingDue),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.danger,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                );

                if (stackInputs) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [paidField, const SizedBox(height: 6), dueBox],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: paidField),
                    const SizedBox(width: 10),
                    dueBox,
                  ],
                );
              },
            ),
          ],

          // Projected Customer Balance for Unpaid / Partially Paid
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
                children: [
                  Expanded(
                    child: Text(
                      '${_selectedCustomer!.name} new balance:',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Text(
                            'Grand Total',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusBg,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                _paymentStatusDisplayLabel(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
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
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      Text(
                        'Amount Paid: ${DashboardFormatters.currency(paidAmount)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        'Remaining Due: ${DashboardFormatters.currency(remainingDue)}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: remainingDue > 0
                              ? AppColors.danger
                              : AppColors.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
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
                  if (needsCustomer && _selectedCustomer == null) ...[
                    const SizedBox(width: 8),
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
                ],
              ),
            ),
          ],

          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: ElevatedButton.icon(
              onPressed: _canCheckout ? _processCheckout : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.surfaceSubtle,
                disabledForegroundColor: AppColors.textMuted,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                ),
              ),
              icon: _isProcessingSale
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 17),
              label: Text(
                _isProcessingSale ? 'Processing...' : 'Complete Sale (F9)',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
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
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          textAlign: TextAlign.right,
          maxLines: 1,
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

  Future<void> _showCompactCartBottomSheet() async {
    _isCompactCartSheetOpen = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.92,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
                child: Row(
                  children: [
                    const Spacer(),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          tooltip: 'Close Cart',
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: _cartSheetTick,
                  builder: (_, __, ___) => _buildCartPanel(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    _isCompactCartSheetOpen = false;
  }
}
