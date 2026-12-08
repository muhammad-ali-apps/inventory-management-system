import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../models/customer_model.dart';
import '../../models/dashboard_models.dart';
import '../../models/product_model.dart';
import '../../models/supplier_model.dart';
import '../../utils/accounting_display_utils.dart';
import '../../utils/constants.dart';

class _ChatMessage {
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final String? actionLabel;
  final String? actionRoute;

  const _ChatMessage({
    required this.text,
    required this.isUser,
    required this.timestamp,
    this.actionLabel,
    this.actionRoute,
  });
}

/// Offline-first, live-data Business Assistant docked at the bottom-right
/// of the Dashboard. Answers practical store queries from loaded SQLite data
/// (English & Roman Urdu) with zero external API dependencies or fake data.
class DashboardChatbot extends StatefulWidget {
  final DashboardViewData data;
  final List<Product> products;
  final List<Customer> customers;
  final List<Supplier> suppliers;
  final ValueChanged<String> onNavigate;

  const DashboardChatbot({
    super.key,
    required this.data,
    required this.products,
    required this.customers,
    required this.suppliers,
    required this.onNavigate,
  });

  @override
  State<DashboardChatbot> createState() => _DashboardChatbotState();
}

class _DashboardChatbotState extends State<DashboardChatbot>
    with TickerProviderStateMixin {
  static final DateFormat _timeFmt = DateFormat('hh:mm a');

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocusNode = FocusNode();

  late final AnimationController _logoAnimController;
  late final Animation<double> _logoFloatAnim;
  late final Animation<double> _logoScaleAnim;

  late final AnimationController _dotAnimController;
  late final Animation<double> _dotPulseScale;
  late final Animation<double> _dotPulseOpacity;

  bool _isOpen = false;
  late List<_ChatMessage> _messages;

  static const List<String> _quickPrompts = [
    "Today's Sales",
    'Low Stock',
    'Inventory Value',
    'Balances',
    'Top Products',
    'Categories',
  ];

  @override
  void initState() {
    super.initState();
    _messages = [];

    // Subtle animated motion for the chatbot logo
    _logoAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _logoFloatAnim = Tween<double>(begin: 0.0, end: -3.5).animate(
      CurvedAnimation(parent: _logoAnimController, curve: Curves.easeInOut),
    );
    _logoScaleAnim = Tween<double>(begin: 1.0, end: 1.04).animate(
      CurvedAnimation(parent: _logoAnimController, curve: Curves.easeInOut),
    );

    // Animated green online dot pulse
    _dotAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();

    _dotPulseScale = Tween<double>(begin: 1.0, end: 2.2).animate(
      CurvedAnimation(parent: _dotAnimController, curve: Curves.easeOut),
    );
    _dotPulseOpacity = Tween<double>(begin: 0.75, end: 0.0).animate(
      CurvedAnimation(parent: _dotAnimController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _logoAnimController.dispose();
    _dotAnimController.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _handleSend([String? presetText]) {
    final raw = (presetText ?? _inputController.text).trim();
    if (raw.isEmpty) return;

    if (presetText == null) {
      _inputController.clear();
    }

    final userMsg = _ChatMessage(
      text: raw,
      isUser: true,
      timestamp: DateTime.now(),
    );
    final reply = _generateReply(raw);

    setState(() {
      _messages.add(userMsg);
      _messages.add(reply);
    });
    _scrollToBottom();
    _inputFocusNode.requestFocus();
  }

  _ChatMessage _generateReply(String query) {
    final q = query.toLowerCase().trim();
    final d = widget.data;
    final now = DateTime.now();

    // 1. Greeting / Help
    if (q == 'hi' ||
        q == 'hello' ||
        q == 'salam' ||
        q == 'assalam' ||
        q == 'assalamualaikum' ||
        q.contains('help') ||
        q.contains('kya kar')) {
      return _ChatMessage(
        text:
            'You can ask me:\n'
            '• "Today\'s sales" or "Aaj ki sale"\n'
            '• "Low stock" or "Out of stock"\n'
            '• "Inventory value" or "Total products"\n'
            '• "Outstanding balances" or "Udhaar"\n'
            '• "Top products" or "Brands"\n'
            '• "Categories" or any product name / SKU',
        isUser: false,
        timestamp: now,
      );
    }

    // 2. Today's Sales / Profit
    if (q.contains('today') ||
        q.contains('aaj') ||
        q.contains('daily') ||
        (q.contains('profit') && !q.contains('period'))) {
      final todaySalesText = d.todaySales != null
          ? DashboardFormatters.currency(d.todaySales!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.todaySalesVerifiedBasis, d.todayIncompleteRevenueCount)})';
      final todayProfitText = d.todaySalesProfit != null
          ? DashboardFormatters.currency(d.todaySalesProfit!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.todaySalesProfitVerifiedBasis, d.todayIncompleteProfitCount)})';
      final periodSalesText = d.periodSales != null
          ? DashboardFormatters.currency(d.periodSales!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.periodSalesVerifiedBasis, d.periodIncompleteRevenueCount)})';
      final periodProfitText = d.periodSalesProfit != null
          ? DashboardFormatters.currency(d.periodSalesProfit!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.periodSalesProfitVerifiedBasis, d.periodIncompleteProfitCount)})';

      return _ChatMessage(
        text:
            'Today\'s Net Sales Summary (Pre-Tax):\n'
            '• Net Sales: $todaySalesText\n'
            '• Active Orders: ${d.todaySalesCount} sale${d.todaySalesCount == 1 ? '' : 's'}\n'
            '• Gross Profit: $todayProfitText\n\n'
            'Selected Period (${d.rangeDescription}):\n'
            '• Period Net Sales: $periodSalesText\n'
            '• Period Gross Profit: $periodProfitText',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Sales',
        actionRoute: '/sales',
      );
    }

    // 3. Low Stock / Out of Stock
    if (q.contains('low stock') ||
        q.contains('out of stock') ||
        q.contains('short') ||
        q.contains('khatam') ||
        q.contains('reorder') ||
        q.contains('alert')) {
      final totalAlerts = d.allAlertProducts.length;
      if (totalAlerts == 0) {
        return _ChatMessage(
          text:
              'All ${d.totalProducts} products are sufficiently stocked. There are 0 out-of-stock and 0 low-stock items right now.',
          isUser: false,
          timestamp: now,
        );
      }

      final lines = d.allAlertProducts.take(5).map((p) {
        final status = p.currentQuantity <= 0 ? 'OUT' : 'LOW';
        return '• ${p.name} — ${p.currentQuantity}/${p.minStockLevel} ${p.unit} ($status)';
      }).join('\n');
      final more = totalAlerts > 5 ? '\n...and ${totalAlerts - 5} more.' : '';

      return _ChatMessage(
        text:
            'Stock Alerts: ${d.outOfStockCount} out of stock, ${d.lowStockCount} below minimum.\n\n$lines$more',
        isUser: false,
        timestamp: now,
        actionLabel: 'View Low Stock',
        actionRoute: '/low_stocks',
      );
    }

    // 4. Outstanding Balances / Customer Dues / Supplier Payables
    if (q.contains('balance') ||
        q.contains('udhaar') ||
        q.contains('udhar') ||
        q.contains('due') ||
        q.contains('khata') ||
        q.contains('receivable') ||
        q.contains('payable') ||
        q.contains('customer') ||
        q.contains('supplier')) {
      final net = d.totalReceivables - d.totalPayables;
      final buffer = StringBuffer()
        ..writeln('Outstanding Balances:')
        ..writeln(
          '• Customer Receivables: ${DashboardFormatters.currency(d.totalReceivables)} (${d.receivableCustomers.length} customer${d.receivableCustomers.length == 1 ? '' : 's'})',
        )
        ..writeln(
          '• Supplier Payables: ${DashboardFormatters.currency(d.totalPayables)} (${d.payableSuppliers.length} supplier${d.payableSuppliers.length == 1 ? '' : 's'})',
        )
        ..writeln('• Net Position: ${DashboardFormatters.currency(net)}');

      if (d.receivableCustomers.isNotEmpty) {
        buffer.writeln('\nTop Customer Dues:');
        for (final c in d.receivableCustomers.take(3)) {
          buffer.writeln(
            '• ${c.name}: ${DashboardFormatters.currency(c.outstandingBalance)}',
          );
        }
      }
      if (d.payableSuppliers.isNotEmpty) {
        buffer.writeln('\nTop Supplier Payables:');
        for (final s in d.payableSuppliers.take(3)) {
          buffer.writeln(
            '• ${s.name}: ${DashboardFormatters.currency(s.balance)}',
          );
        }
      }

      return _ChatMessage(
        text: buffer.toString().trim(),
        isUser: false,
        timestamp: now,
        actionLabel: q.contains('supplier') || q.contains('payable')
            ? 'Open Purchases'
            : 'Open Customers',
        actionRoute: q.contains('supplier') || q.contains('payable')
            ? '/purchases'
            : '/customers',
      );
    }

    // 5. Inventory Value / Total Stock
    if (q.contains('inventory') ||
        q.contains('stock value') ||
        q.contains('valuation') ||
        q.contains('total product') ||
        q.contains('kitna maal') ||
        q.contains('stock')) {
      return _ChatMessage(
        text:
            'Inventory Overview:\n'
            '• Active Products: ${d.totalProducts}\n'
            '• Healthy Stock: ${d.inStockCount} products\n'
            '• Available Units: ${d.totalStockUnits} unit${d.totalStockUnits == 1 ? '' : 's'}\n'
            '• Purchase-Cost Value: ${DashboardFormatters.currency(d.inventoryCostValue)}\n'
            '• Estimated Retail Value: ${DashboardFormatters.currency(d.inventoryRetailValue)}',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Catalog',
        actionRoute: '/products',
      );
    }

    // 6. Top-Selling Products
    if (q.contains('top') ||
        q.contains('best') ||
        q.contains('selling') ||
        q.contains('zyada')) {
      if (d.topSellingProducts.isEmpty) {
        return _ChatMessage(
          text:
              'No product sales have been recorded for ${d.rangeDescription}. Top-selling products will appear once sales are made.',
          isUser: false,
          timestamp: now,
          actionLabel: 'New Sale',
          actionRoute: '/add_sale',
        );
      }

      final lines = d.topSellingProducts.take(5).toList().asMap().entries.map((e) {
        final p = e.value;
        final brandTag =
            (p.brand != null && p.brand!.trim().isNotEmpty) ? ' (${p.brand})' : '';
        final unitsText = p.unitsSold != null
            ? '${p.unitsSold} sold'
            : 'Units Incomplete (verified: ${p.verifiedBasisUnitsSold})';
        final revText = p.revenue != null
            ? DashboardFormatters.currency(p.revenue!)
            : 'Incomplete (verified: ${DashboardFormatters.currency(p.verifiedBasisRevenue)})';
        return '${e.key + 1}. ${p.displayName}$brandTag — $unitsText, $revText';
      }).join('\n');

      return _ChatMessage(
        text: 'Top-Selling Products (${d.rangeDescription}):\n$lines',
        isUser: false,
        timestamp: now,
        actionLabel: 'View All Products',
        actionRoute: '/products',
      );
    }

    // 7. Brand Performance
    if (q.contains('brand')) {
      if (d.brandPerformance.isEmpty) {
        return _ChatMessage(
          text:
              'No brands are assigned to products yet. Assign brands in the Product Catalog to track brand sales and stock value.',
          isUser: false,
          timestamp: now,
          actionLabel: 'Open Catalog',
          actionRoute: '/products',
        );
      }

      final lines = d.brandPerformance.take(5).map((b) {
        final unitsText = b.unitsSold != null
            ? '${b.unitsSold} sold'
            : 'Units Incomplete';
        final revText = b.revenue != null
            ? DashboardFormatters.currency(b.revenue!)
            : 'Incomplete (verified: ${DashboardFormatters.currency(b.verifiedBasisRevenue)})';
        return '• ${b.brand} — ${b.productCount} prod, $unitsText, Rev: $revText, Stock: ${DashboardFormatters.currency(b.stockValue)}';
      }).join('\n');

      return _ChatMessage(
        text: 'Brand Performance (${d.rangeDescription}):\n$lines',
        isUser: false,
        timestamp: now,
        actionLabel: 'View Brands',
        actionRoute: '/products',
      );
    }

    // 8. Categories
    if (q.contains('categor') || q.contains('mobile') || q.contains('laptop')) {
      if (d.categoryStock.isEmpty) {
        return _ChatMessage(
          text:
              'No category stock data is available yet. Add products to see category-wise stock and cost value.',
          isUser: false,
          timestamp: now,
          actionLabel: 'Open Catalog',
          actionRoute: '/products',
        );
      }

      final filtered = q.contains('laptop')
          ? d.categoryStock.where((c) => c.groupType == 'laptop').toList()
          : q.contains('mobile')
              ? d.categoryStock.where((c) => c.groupType == 'mobile').toList()
              : d.categoryStock;

      if (filtered.isEmpty) {
        return _ChatMessage(
          text: 'No stocked products found in that category group.',
          isUser: false,
          timestamp: now,
        );
      }

      final lines = filtered.take(6).map((c) {
        return '• ${c.categoryName} (${c.groupLabel}) — ${c.totalUnits} units, Cost: ${DashboardFormatters.currency(c.costValue)}';
      }).join('\n');

      return _ChatMessage(
        text: 'Category-wise Stock:\n$lines',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Catalog',
        actionRoute: '/products',
      );
    }

    // 9. Sales & Purchases Period Summary
    if (q.contains('sale') || q.contains('purchase') || q.contains('summary')) {
      final periodSalesText = d.periodSales != null
          ? DashboardFormatters.currency(d.periodSales!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.periodSalesVerifiedBasis, d.periodIncompleteRevenueCount)})';
      final diffText = d.periodSales != null
          ? DashboardFormatters.currency(d.periodSales! - d.periodNetPurchases)
          : AccountingDisplayUtils.incompleteLabel;
      final profitText = d.periodSalesProfit != null
          ? DashboardFormatters.currency(d.periodSalesProfit!)
          : '${AccountingDisplayUtils.incompleteLabel} (${AccountingDisplayUtils.verifiedBasisCurrencyNote(d.periodSalesProfitVerifiedBasis, d.periodIncompleteProfitCount)})';

      return _ChatMessage(
        text:
            'Period Summary (${d.rangeDescription}):\n'
            '• Period Net Sales (Pre-Tax): $periodSalesText (${d.periodSalesCount} sales)\n'
            '• Net Purchases: ${DashboardFormatters.currency(d.periodNetPurchases)} (${d.periodPurchasesCount} POs)\n'
            '• Sales - Net Purchases: $diffText\n'
            '• Gross Profit: $profitText',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Reports',
        actionRoute: '/reports',
      );
    }

    // 10. Direct Product, Customer, or Supplier Lookup
    final productMatches = widget.products.where((p) {
      return p.name.toLowerCase().contains(q) ||
          (p.sku?.toLowerCase().contains(q) ?? false) ||
          (p.barcode?.toLowerCase().contains(q) ?? false) ||
          (p.brand?.toLowerCase().contains(q) ?? false) ||
          (p.category?.toLowerCase().contains(q) ?? false);
    }).toList();

    if (productMatches.isNotEmpty) {
      final lines = productMatches.take(5).map((p) {
        final stockTag = p.currentQuantity <= 0
            ? 'Out of Stock'
            : (p.currentQuantity < p.minStockLevel ? 'Low Stock' : 'In Stock');
        return '• ${p.name} — Qty: ${p.currentQuantity} ${p.unit} ($stockTag) | Sale: ${DashboardFormatters.currency(p.sellingPrice)} | Cost: ${DashboardFormatters.currency(p.buyingPrice)}';
      }).join('\n');
      final more = productMatches.length > 5
          ? '\n...and ${productMatches.length - 5} more matching products.'
          : '';

      return _ChatMessage(
        text: 'Matching Products (${productMatches.length}):\n$lines$more',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Catalog',
        actionRoute: '/products',
      );
    }

    final customerMatches = widget.customers.where((c) {
      return c.name.toLowerCase().contains(q) ||
          (c.phone?.toLowerCase().contains(q) ?? false);
    }).toList();

    if (customerMatches.isNotEmpty) {
      final lines = customerMatches.take(5).map((c) {
        final status = c.outstandingBalance > 0
            ? 'Due: ${DashboardFormatters.currency(c.outstandingBalance)}'
            : 'Settled';
        return '• ${c.name} — $status | Total Spent: ${DashboardFormatters.currency(c.totalSpent)}';
      }).join('\n');
      return _ChatMessage(
        text: 'Matching Customers (${customerMatches.length}):\n$lines',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Customers',
        actionRoute: '/customers',
      );
    }

    final supplierMatches = widget.suppliers.where((s) {
      return s.name.toLowerCase().contains(q) ||
          (s.company?.toLowerCase().contains(q) ?? false) ||
          (s.phone?.toLowerCase().contains(q) ?? false);
    }).toList();

    if (supplierMatches.isNotEmpty) {
      final lines = supplierMatches.take(5).map((s) {
        final status = s.balance > 0
            ? 'Payable: ${DashboardFormatters.currency(s.balance)}'
            : 'Settled';
        return '• ${s.name} — $status';
      }).join('\n');
      return _ChatMessage(
        text: 'Matching Suppliers (${supplierMatches.length}):\n$lines',
        isUser: false,
        timestamp: now,
        actionLabel: 'Open Purchases',
        actionRoute: '/purchases',
      );
    }

    // Fallback
    return _ChatMessage(
      text:
          'No matching record found for "$query". Try asking about Today\'s Sales, Low Stock, Inventory Value, Balances, Brands, Categories, or type a product name or SKU.',
      isUser: false,
      timestamp: now,
    );
  }

  /// Animated emerald online indicator dot with subtle pulsing ring.
  Widget _buildAnimatedOnlineDot({double dotSize = 11}) {
    return SizedBox(
      width: dotSize * 2,
      height: dotSize * 2,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _dotAnimController,
            builder: (context, _) {
              return Transform.scale(
                scale: _dotPulseScale.value,
                child: Opacity(
                  opacity: _dotPulseOpacity.value,
                  child: Container(
                    width: dotSize,
                    height: dotSize,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              );
            },
          ),
          Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              color: const Color(0xFF10B981),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.8),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final double panelWidth = screenWidth < 460 ? screenWidth - 28 : 370;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_isOpen) ...[
          Material(
            color: Colors.transparent,
            child: Container(
              width: panelWidth,
              height: 460,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                border: Border.all(color: AppColors.borderStrong, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.secondary.withValues(alpha: 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  // Header (Business Assistant + Chatbot Logo + Close only)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    color: AppColors.secondary,
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(
                                Icons.smart_toy_rounded,
                                size: 19,
                                color: Colors.white,
                              ),
                            ),
                            Positioned(
                              right: -5,
                              bottom: -5,
                              child: _buildAnimatedOnlineDot(dotSize: 8.5),
                            ),
                          ],
                        ),
                        const SizedBox(width: 11),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Business Assistant',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                'Online',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF34D399),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => setState(() => _isOpen = false),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Quick Prompt Bar
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.background,
                      border: Border(
                        bottom: BorderSide(color: AppColors.cardBorder),
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (int i = 0; i < _quickPrompts.length; i++) ...[
                            InkWell(
                              onTap: () => _handleSend(_quickPrompts[i]),
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusSm),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4.5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusSm),
                                  border: Border.all(
                                    color: AppColors.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  _quickPrompts[i],
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                            if (i < _quickPrompts.length - 1)
                              const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Message List or Centered Animated Chatbot Empty State
                  Expanded(
                    child: _messages.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedBuilder(
                                    animation: _logoAnimController,
                                    builder: (context, child) {
                                      return Transform.translate(
                                        offset: Offset(
                                          0,
                                          _logoFloatAnim.value,
                                        ),
                                        child: Transform.scale(
                                          scale: _logoScaleAnim.value,
                                          child: child,
                                        ),
                                      );
                                    },
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 60,
                                          height: 60,
                                          decoration: BoxDecoration(
                                            color: AppColors.secondary,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: AppColors.primary
                                                  .withValues(alpha: 0.45),
                                              width: 1.5,
                                            ),
                                          ),
                                          child: const Center(
                                            child: Icon(
                                              Icons.smart_toy_rounded,
                                              size: 30,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: -3,
                                          bottom: -3,
                                          child: _buildAnimatedOnlineDot(
                                            dotSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  const Text(
                                    'Hey!',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    'Welcome to Business Assistant',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(12),
                            itemCount: _messages.length,
                            itemBuilder: (context, idx) =>
                                _buildBubble(_messages[idx]),
                          ),
                  ),

                  // Input Bar (Send button included inside TextField)
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        top: BorderSide(color: AppColors.cardBorder),
                      ),
                    ),
                    child: TextField(
                      controller: _inputController,
                      focusNode: _inputFocusNode,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _handleSend(),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Ask anything about your business',
                        hintStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.fromLTRB(
                          14,
                          10,
                          6,
                          10,
                        ),
                        filled: true,
                        fillColor: AppColors.background,
                        suffixIcon: IconButton(
                          onPressed: () => _handleSend(),
                          tooltip: 'Send',
                          splashRadius: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          icon: const Icon(
                            Icons.send_rounded,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                        suffixIconConstraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 36,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: const BorderSide(
                            color: AppColors.cardBorder,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: const BorderSide(
                            color: AppColors.cardBorder,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: const BorderSide(
                            color: AppColors.primary,
                            width: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Docked Launcher:
        // - Closed: Just the animated chatbot logo with animated bottom-right green online dot
        // - Open: Chatbot logo + "Business Assistant"
        Tooltip(
          message: 'Business Assistant',
          child: _isOpen
              ? Material(
                  color: AppColors.secondary,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  elevation: 3,
                  shadowColor: AppColors.secondary.withValues(alpha: 0.25),
                  child: InkWell(
                    onTap: () => setState(() => _isOpen = false),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                        border: Border.all(color: AppColors.sidebarDivider),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.smart_toy_rounded,
                            size: 18,
                            color: AppColors.sidebarActive,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Business Assistant',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : AnimatedBuilder(
                  animation: _logoAnimController,
                  builder: (context, child) {
                    return Transform.translate(
                      offset: Offset(0, _logoFloatAnim.value),
                      child: Transform.scale(
                        scale: _logoScaleAnim.value,
                        child: child,
                      ),
                    );
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Material(
                        color: AppColors.secondary,
                        shape: const CircleBorder(),
                        elevation: 4,
                        shadowColor: AppColors.secondary.withValues(alpha: 0.28),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            setState(() => _isOpen = true);
                            _scrollToBottom();
                            _inputFocusNode.requestFocus();
                          },
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.primary.withValues(alpha: 0.55),
                                width: 1.5,
                              ),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.smart_toy_rounded,
                                size: 25,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: -3,
                        bottom: -3,
                        child: IgnorePointer(
                          child: _buildAnimatedOnlineDot(dotSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildBubble(_ChatMessage msg) {
    return Align(
      alignment: msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: const BoxConstraints(maxWidth: 295),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: msg.isUser ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: msg.isUser
              ? null
              : Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              msg.text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: msg.isUser ? Colors.white : AppColors.textPrimary,
              ),
            ),
            if (msg.actionLabel != null && msg.actionRoute != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  setState(() => _isOpen = false);
                  widget.onNavigate(msg.actionRoute!);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primaryDark,
                  side: const BorderSide(color: AppColors.accentSoft),
                  backgroundColor: AppColors.primaryLight,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Text(msg.actionLabel!),
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                _timeFmt.format(msg.timestamp),
                style: TextStyle(
                  fontSize: 9.5,
                  color: msg.isUser
                      ? AppColors.sidebarTextMuted
                      : AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
