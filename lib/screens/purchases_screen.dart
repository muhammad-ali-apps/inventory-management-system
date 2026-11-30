import 'package:flutter/material.dart';
import '../models/purchase_model.dart';
import '../models/supplier_model.dart';
import '../models/product_model.dart';
import '../database/purchase_repository.dart';
import '../database/supplier_repository.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  _PurchasesScreenState createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen>
    with SingleTickerProviderStateMixin {
  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final SupplierRepository _supplierRepo = SupplierRepository();
  final ProductRepository _productRepo = ProductRepository();

  late TabController _tabController;

  List<Purchase> _purchases = [];
  List<Supplier> _suppliers = [];
  List<Product> _products = [];
  bool _isLoading = true;
  double _totalSupplierBalance = 0.0;
  double _totalPurchasesAmount = 0.0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final purchases = await _purchaseRepo.getAllPurchases();
      final suppliers = await _supplierRepo.getAllSuppliers();
      final products = await _productRepo.getAllProducts();
      final totalBalance = await _supplierRepo.getTotalSupplierBalance();
      final totalPurchases = await _purchaseRepo.getTotalPurchasesAmount();

      setState(() {
        _purchases = purchases;
        _suppliers = suppliers;
        _products = products;
        _totalSupplierBalance = totalBalance;
        _totalPurchasesAmount = totalPurchases;
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading purchases data: $e");
      setState(() => _isLoading = false);
    }
  }

  void _openAddSupplierDialog({Supplier? supplier}) {
    final nameCtrl = TextEditingController(text: supplier?.name ?? '');
    final companyCtrl = TextEditingController(text: supplier?.company ?? '');
    final phoneCtrl = TextEditingController(text: supplier?.phone ?? '');
    final emailCtrl = TextEditingController(text: supplier?.email ?? '');
    final addrCtrl = TextEditingController(text: supplier?.address ?? '');
    final balanceCtrl = TextEditingController(
      text: supplier != null ? supplier.balance.toStringAsFixed(0) : '0',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          supplier == null ? 'Add New Supplier / Vendor' : 'Edit Supplier',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 450),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Contact Person Name *',
                  ),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: companyCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Company / Business Name',
                  ),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(labelText: 'Phone / WhatsApp *'),
                  keyboardType: TextInputType.phone,
                ),
                SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(labelText: 'Email Address'),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: addrCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Office / City Address',
                  ),
                ),
                if (supplier == null) ...[
                  SizedBox(height: 10),
                  TextField(
                    controller: balanceCtrl,
                    style: TextStyle(color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Opening Balance Owed (Rs)',
                    ),
                    keyboardType: TextInputType.number,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isNotEmpty) {
                if (supplier == null) {
                  final newSup = Supplier(
                    name: nameCtrl.text.trim(),
                    company: companyCtrl.text.trim().isNotEmpty
                        ? companyCtrl.text.trim()
                        : null,
                    phone: phoneCtrl.text.trim().isNotEmpty
                        ? phoneCtrl.text.trim()
                        : null,
                    email: emailCtrl.text.trim().isNotEmpty
                        ? emailCtrl.text.trim()
                        : null,
                    address: addrCtrl.text.trim().isNotEmpty
                        ? addrCtrl.text.trim()
                        : null,
                    balance: double.tryParse(balanceCtrl.text.trim()) ?? 0.0,
                  );
                  await _supplierRepo.addSupplier(newSup);
                } else {
                  supplier.name = nameCtrl.text.trim();
                  supplier.company = companyCtrl.text.trim().isNotEmpty
                      ? companyCtrl.text.trim()
                      : null;
                  supplier.phone = phoneCtrl.text.trim().isNotEmpty
                      ? phoneCtrl.text.trim()
                      : null;
                  supplier.email = emailCtrl.text.trim().isNotEmpty
                      ? emailCtrl.text.trim()
                      : null;
                  supplier.address = addrCtrl.text.trim().isNotEmpty
                      ? addrCtrl.text.trim()
                      : null;
                  await _supplierRepo.updateSupplier(supplier);
                }
                Navigator.pop(ctx);
                _loadData();
              }
            },
            child: Text('Save Supplier'),
          ),
        ],
      ),
    );
  }

  void _openPaySupplierDialog(Supplier supplier) {
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController(text: 'Payment to supplier');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Pay Supplier / Vendor',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Supplier: ${supplier.name} (${supplier.company ?? "Vendor"})',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            Text(
              'Current Payable Balance: Rs ${supplier.balance.toStringAsFixed(2)}',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.danger,
                fontWeight: FontWeight.bold,
              ),
            ),
            SizedBox(height: 14),
            TextField(
              controller: amountCtrl,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              decoration: InputDecoration(
                labelText: 'Amount Paid (Rs) *',
                prefixText: 'Rs ',
              ),
              keyboardType: TextInputType.number,
            ),
            SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(labelText: 'Payment Note / Cheque #'),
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
              final paid = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
              if (paid > 0 && supplier.id != null) {
                await _supplierRepo.adjustSupplierBalance(supplier.id!, -paid);
                Navigator.pop(ctx);
                _loadData();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Paid Rs ${paid.toStringAsFixed(0)} to ${supplier.name}.',
                    ),
                    backgroundColor: AppColors.success,
                  ),
                );
              }
            },
            child: Text('Record Payment'),
          ),
        ],
      ),
    );
  }

  void _openCreatePurchaseDialog() {
    Supplier? selectedSupplier = _suppliers.isNotEmpty
        ? _suppliers.first
        : null;
    Product? selectedProduct = _products.isNotEmpty ? _products.first : null;

    final invoiceCtrl = TextEditingController(
      text:
          'PO-${DateTime.now().millisecondsSinceEpoch.toString().substring(6)}',
    );
    final qtyCtrl = TextEditingController(text: '10');
    final costPriceCtrl = TextEditingController(
      text: selectedProduct != null
          ? selectedProduct.buyingPrice.toStringAsFixed(0)
          : '0',
    );
    final paidAmountCtrl = TextEditingController();
    String paymentMethod = 'Cash';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final qty = int.tryParse(qtyCtrl.text) ?? 0;
          final cost = double.tryParse(costPriceCtrl.text) ?? 0.0;
          final total = qty * cost;

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Icon(Icons.add_shopping_cart_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'New Purchase & Stock Inward',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Supplier Dropdown
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<Supplier?>(
                            initialValue: selectedSupplier,
                            decoration: InputDecoration(
                              labelText: 'Supplier / Vendor *',
                            ),
                            items: _suppliers
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(
                                      '${s.name} (${s.company ?? "Vendor"})',
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) =>
                                setModalState(() => selectedSupplier = val),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.person_add_rounded,
                            color: AppColors.primary,
                          ),
                          tooltip: 'Add Supplier',
                          onPressed: () {
                            _openAddSupplierDialog();
                          },
                        ),
                      ],
                    ),
                    SizedBox(height: 12),

                    // Invoice No
                    TextField(
                      controller: invoiceCtrl,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Purchase Invoice / PO Number *',
                      ),
                    ),
                    SizedBox(height: 12),

                    // Product Selector
                    DropdownButtonFormField<Product?>(
                      initialValue: selectedProduct,
                      decoration: InputDecoration(
                        labelText: 'Product to Restock *',
                      ),
                      items: _products
                          .map(
                            (p) => DropdownMenuItem(
                              value: p,
                              child: Text(
                                '${p.name} (Stock: ${p.currentQuantity})',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        setModalState(() {
                          selectedProduct = val;
                          if (val != null) {
                            costPriceCtrl.text = val.buyingPrice
                                .toStringAsFixed(0);
                          }
                        });
                      },
                    ),
                    SizedBox(height: 12),

                    // Qty & Unit Cost
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Received Qty *',
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: costPriceCtrl,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Cost Price (Rs) *',
                              prefixText: 'Rs ',
                            ),
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setModalState(() {}),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 12),

                    // Total Calculation Banner
                    Container(
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total Purchase Bill:',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppColors.primaryDark,
                            ),
                          ),
                          Text(
                            'Rs ${total.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 16,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 12),

                    // Payment
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: paymentMethod,
                            decoration: InputDecoration(
                              labelText: 'Payment Mode',
                            ),
                            items: ['Cash', 'Bank', 'Credit (Unpaid)']
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      m,
                                      style: TextStyle(fontSize: 13),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setModalState(() {
                                  paymentMethod = val;
                                  if (val == 'Cash' || val == 'Bank') {
                                    paidAmountCtrl.text = total.toStringAsFixed(
                                      0,
                                    );
                                  } else {
                                    paidAmountCtrl.text = '0';
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: paidAmountCtrl,
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Amount Paid (Rs)',
                              hintText: total.toStringAsFixed(0),
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (selectedProduct == null || qty <= 0) {
                    return;
                  }

                  final paid =
                      double.tryParse(paidAmountCtrl.text.trim()) ??
                      (paymentMethod == 'Credit (Unpaid)' ? 0.0 : total);
                  final due = (total - paid) > 0 ? (total - paid) : 0.0;
                  final status = due <= 0
                      ? 'Paid'
                      : (paid > 0 ? 'Partial' : 'Due');

                  final item = PurchaseItem(
                    productId: selectedProduct!.id!,
                    productName: selectedProduct!.name,
                    sku: selectedProduct!.sku,
                    quantity: qty,
                    costPrice: cost,
                    subtotal: total,
                  );

                  final purchase = Purchase(
                    supplierId: selectedSupplier?.id,
                    supplierName: selectedSupplier?.name ?? 'General Supplier',
                    invoiceNo: invoiceCtrl.text.trim().isNotEmpty
                        ? invoiceCtrl.text.trim()
                        : 'PO-${DateTime.now().millisecondsSinceEpoch}',
                    totalAmount: total,
                    paidAmount: paid,
                    dueAmount: due,
                    paymentStatus: status,
                    paymentMethod: paymentMethod,
                    items: [item],
                  );

                  await _purchaseRepo.addPurchase(purchase);
                  Navigator.pop(ctx);
                  _loadData();

                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Purchase saved. Stock increased by $qty units and cost price updated.',
                      ),
                      backgroundColor: AppColors.success,
                    ),
                  );
                },
                child: Text('Receive & Save Stock'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openPurchaseReturnDialog(Purchase purchase) {
    final reasonCtrl = TextEditingController(text: 'Damaged stock');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Return Purchase to Supplier',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PO Invoice: ${purchase.invoiceNo} • Supplier: ${purchase.supplierName}',
            ),
            SizedBox(height: 8),
            Text(
              'Total Return Value: Rs ${purchase.totalAmount.toStringAsFixed(2)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.danger,
              ),
            ),
            SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              style: TextStyle(color: AppColors.textPrimary),
              decoration: InputDecoration(
                labelText: 'Return Reason (e.g. Expired, Damaged)',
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
              final ret = PurchaseReturn(
                purchaseId: purchase.id,
                supplierId: purchase.supplierId,
                supplierName: purchase.supplierName,
                totalAmount: purchase.totalAmount,
                reason: reasonCtrl.text.trim(),
              );

              await _purchaseRepo.addPurchaseReturn(ret, purchase.items);
              Navigator.pop(ctx);
              _loadData();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Purchase returned and stock adjusted.',
                  ),
                  backgroundColor: AppColors.secondary,
                ),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: Text('Confirm Return'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      title: 'Purchases & Supplier Management',
      currentRoute: '/purchases',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadData,
        ),
        SizedBox(width: 8),
      ],
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Top KPI Summary Header
                Container(
                  padding: EdgeInsets.all(16),
                  color: Colors.white,
                  child: Row(
                    children: [
                      _buildSummaryTile(
                        'Total Purchases',
                        'Rs ${_totalPurchasesAmount.toStringAsFixed(0)}',
                        AppColors.primary,
                        Icons.shopping_bag_rounded,
                      ),
                      SizedBox(width: 10),
                      _buildSummaryTile(
                        'Supplier Payable',
                        'Rs ${_totalSupplierBalance.toStringAsFixed(0)}',
                        AppColors.danger,
                        Icons.account_balance_rounded,
                      ),
                      SizedBox(width: 10),
                      _buildSummaryTile(
                        'Suppliers Count',
                        '${_suppliers.length}',
                        AppColors.info,
                        Icons.business_rounded,
                      ),
                      SizedBox(width: 10),
                      _buildSummaryTile(
                        'Purchase Orders',
                        '${_purchases.length}',
                        AppColors.success,
                        Icons.receipt_long_rounded,
                      ),
                    ],
                  ),
                ),

                // Tab Bar
                Container(
                  color: Colors.white,
                  child: TabBar(
                    controller: _tabController,
                    labelColor: AppColors.primary,
                    unselectedLabelColor: AppColors.textSecondary,
                    indicatorColor: AppColors.primary,
                    indicatorWeight: 3,
                    tabs: [
                      Tab(
                        icon: Icon(Icons.receipt_long_rounded, size: 18),
                        text:
                            'Purchase Orders & Stock Inward (${_purchases.length})',
                      ),
                      Tab(
                        icon: Icon(Icons.business_rounded, size: 18),
                        text: 'Suppliers & Vendors (${_suppliers.length})',
                      ),
                    ],
                  ),
                ),

                Divider(height: 1, color: AppColors.cardBorder),

                // Tab Views
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [_buildPurchasesTab(), _buildSuppliersTab()],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSummaryTile(
    String label,
    String value,
    Color color,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18),
            SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPurchasesTab() {
    return Column(
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: AppColors.surfaceSubtle,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Purchase History & Stock Inward Records',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.textPrimary,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _openCreatePurchaseDialog,
                icon: Icon(Icons.add_rounded, size: 16),
                label: Text('New Purchase Order'),
                style: ElevatedButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _purchases.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.shopping_cart_outlined,
                        size: 50,
                        color: AppColors.textMuted,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'No purchase orders yet',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: 8),
                      ElevatedButton.icon(
                        onPressed: _openCreatePurchaseDialog,
                        icon: Icon(Icons.add_rounded),
                        label: Text('Add Purchase Order'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.all(14),
                  itemCount: _purchases.length,
                  itemBuilder: (context, idx) {
                    final po = _purchases[idx];
                    return Container(
                      margin: EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              padding: EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.primaryLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.inventory_2_rounded,
                                color: AppColors.primary,
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        po.invoiceNo,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: po.paymentStatus == 'Paid'
                                              ? AppColors.successLight
                                              : AppColors.warningLight,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          po.paymentStatus.toUpperCase(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: po.paymentStatus == 'Paid'
                                                ? AppColors.success
                                                : AppColors.warning,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'Supplier: ${po.supplierName} • Mode: ${po.paymentMethod}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  if (po.items.isNotEmpty)
                                    Text(
                                      'Items: ${po.items.map((i) => "${i.productName} (${i.quantity}pcs)").join(", ")}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textMuted,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Rs ${po.totalAmount.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: AppColors.primary,
                                  ),
                                ),
                                if (po.dueAmount > 0)
                                  Text(
                                    'Due: Rs ${po.dueAmount.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.danger,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                              ],
                            ),
                            SizedBox(width: 10),
                            IconButton(
                              icon: Icon(
                                Icons.assignment_return_rounded,
                                color: AppColors.danger,
                              ),
                              tooltip: 'Return to Supplier',
                              onPressed: () => _openPurchaseReturnDialog(po),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSuppliersTab() {
    return Column(
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: AppColors.surfaceSubtle,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Suppliers, Vendors & Accounts Payable',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: AppColors.textPrimary,
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _openAddSupplierDialog(),
                icon: Icon(Icons.person_add_rounded, size: 16),
                label: Text('Add Supplier'),
                style: ElevatedButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _suppliers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.business_outlined,
                        size: 50,
                        color: AppColors.textMuted,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'No suppliers registered yet',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: 8),
                      ElevatedButton.icon(
                        onPressed: () => _openAddSupplierDialog(),
                        icon: Icon(Icons.add_rounded),
                        label: Text('Add First Supplier'),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.all(14),
                  itemCount: _suppliers.length,
                  itemBuilder: (context, idx) {
                    final sup = _suppliers[idx];
                    return Container(
                      margin: EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: Padding(
                        padding: EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.infoLight,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: Text(
                                  sup.name.isNotEmpty
                                      ? sup.name[0].toUpperCase()
                                      : 'S',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                    color: AppColors.info,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sup.name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  if (sup.company != null &&
                                      sup.company!.isNotEmpty)
                                    Text(
                                      sup.company!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  Text(
                                    'Phone: ${sup.phone ?? "N/A"} • ${sup.address ?? "No address"}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Balance Owed:',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  'Rs ${sup.balance.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: sup.balance > 0
                                        ? AppColors.danger
                                        : AppColors.success,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(width: 10),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ElevatedButton(
                                  onPressed: () => _openPaySupplierDialog(sup),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    textStyle: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  child: Text('Pay / Vasooli'),
                                ),
                                SizedBox(width: 6),
                                IconButton(
                                  icon: Icon(
                                    Icons.edit_rounded,
                                    color: AppColors.textSecondary,
                                    size: 18,
                                  ),
                                  onPressed: () =>
                                      _openAddSupplierDialog(supplier: sup),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
