import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/customer_model.dart';
import '../models/sale_model.dart';
import '../database/customer_repository.dart';
import '../database/sale_repository.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  _CustomersScreenState createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final CustomerRepository _customerRepo = CustomerRepository();
  final SaleRepository _saleRepo = SaleRepository();

  List<Customer> _customers = [];
  List<Customer> _filteredCustomers = [];
  List<Sale> _allSales = [];
  bool _isLoading = true;
  String _selectedFilter = 'all'; // all, udhaar, cleared
  String _searchQuery = '';
  double _totalUdhaar = 0.0;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final customers = await _customerRepo.getAllCustomers();
      final totalUdhaar = await _customerRepo.getTotalUdhaarBalance();
      final sales = await _saleRepo.getAllSales();

      setState(() {
        _customers = customers;
        _totalUdhaar = totalUdhaar;
        _allSales = sales;
        _isLoading = false;
      });

      _applyFilters();
    } catch (e) {
      print("Error loading customers: $e");
      setState(() => _isLoading = false);
    }
  }

  void _applyFilters() {
    setState(() {
      _filteredCustomers = _customers.where((c) {
        final matchesSearch =
            _searchQuery.isEmpty ||
            c.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
            (c.phone?.toLowerCase() ?? '').contains(
              _searchQuery.toLowerCase(),
            ) ||
            (c.address?.toLowerCase() ?? '').contains(
              _searchQuery.toLowerCase(),
            );

        bool matchesFilter = true;
        if (_selectedFilter == 'udhaar') {
          matchesFilter = c.outstandingBalance > 0;
        } else if (_selectedFilter == 'cleared') {
          matchesFilter = c.outstandingBalance <= 0;
        }

        return matchesSearch && matchesFilter;
      }).toList();
    });
  }

  void _openAddCustomerDialog({Customer? customer}) {
    final nameCtrl = TextEditingController(text: customer?.name ?? '');
    final phoneCtrl = TextEditingController(text: customer?.phone ?? '');
    final emailCtrl = TextEditingController(text: customer?.email ?? '');
    final addrCtrl = TextEditingController(text: customer?.address ?? '');
    final balanceCtrl = TextEditingController(
      text: customer != null
          ? customer.outstandingBalance.toStringAsFixed(0)
          : '0',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          customer == null ? 'Register New Customer' : 'Edit Customer Profile',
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
                    labelText: 'Full Name *',
                    prefixIcon: Icon(Icons.person_rounded),
                  ),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Phone / WhatsApp *',
                    prefixIcon: Icon(Icons.phone_rounded),
                  ),
                  keyboardType: TextInputType.phone,
                ),
                SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Email Address (Optional)',
                    prefixIcon: Icon(Icons.email_rounded),
                  ),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: addrCtrl,
                  style: TextStyle(color: AppColors.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Address / Area',
                    prefixIcon: Icon(Icons.location_on_rounded),
                  ),
                ),
                if (customer == null) ...[
                  SizedBox(height: 10),
                  TextField(
                    controller: balanceCtrl,
                    style: TextStyle(color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Opening Udhaar / Due Balance (Rs)',
                      prefixIcon: Icon(Icons.account_balance_wallet_rounded),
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
                if (customer == null) {
                  final newCust = Customer(
                    name: nameCtrl.text.trim(),
                    phone: phoneCtrl.text.trim().isNotEmpty
                        ? phoneCtrl.text.trim()
                        : null,
                    email: emailCtrl.text.trim().isNotEmpty
                        ? emailCtrl.text.trim()
                        : null,
                    address: addrCtrl.text.trim().isNotEmpty
                        ? addrCtrl.text.trim()
                        : null,
                    outstandingBalance:
                        double.tryParse(balanceCtrl.text.trim()) ?? 0.0,
                  );
                  await _customerRepo.addCustomer(newCust);
                } else {
                  customer.name = nameCtrl.text.trim();
                  customer.phone = phoneCtrl.text.trim().isNotEmpty
                      ? phoneCtrl.text.trim()
                      : null;
                  customer.email = emailCtrl.text.trim().isNotEmpty
                      ? emailCtrl.text.trim()
                      : null;
                  customer.address = addrCtrl.text.trim().isNotEmpty
                      ? addrCtrl.text.trim()
                      : null;
                  await _customerRepo.updateCustomer(customer);
                }
                Navigator.pop(ctx);
                _loadData();
              }
            },
            child: Text('Save Customer'),
          ),
        ],
      ),
    );
  }

  void _openReceivePaymentDialog(Customer customer) {
    final amountCtrl = TextEditingController(
      text: customer.outstandingBalance.toStringAsFixed(0),
    );
    final notesCtrl = TextEditingController(text: 'Khata Vasooli payment');
    String paymentMethod = 'Cash';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Icon(Icons.payments_rounded, color: AppColors.success),
                SizedBox(width: 8),
                Text(
                  'Receive Udhaar Payment (Vasooli)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 450),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerLight,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Outstanding Udhaar:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.danger,
                          ),
                        ),
                        Text(
                          'Rs ${customer.outstandingBalance.toStringAsFixed(2)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 14),
                  TextField(
                    controller: amountCtrl,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount Received (Rs) *',
                      prefixText: 'Rs ',
                      prefixIcon: Icon(
                        Icons.attach_money_rounded,
                        color: AppColors.success,
                      ),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: InputDecoration(
                      labelText: 'Payment Method',
                      prefixIcon: Icon(Icons.credit_card_rounded),
                    ),
                    items:
                        [
                              'Cash',
                              'Bank Transfer',
                              'Online / JazzCash / Easypaisa',
                            ]
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(m, style: TextStyle(fontSize: 13)),
                              ),
                            )
                            .toList(),
                    onChanged: (val) {
                      if (val != null) setModalState(() => paymentMethod = val);
                    },
                  ),
                  SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Notes / Receipt Reference',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: () async {
                  final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (amount > 0 && customer.id != null) {
                    final payment = CustomerPayment(
                      customerId: customer.id!,
                      amount: amount,
                      paymentMethod: paymentMethod,
                      notes: notesCtrl.text.trim(),
                    );
                    await _customerRepo.recordPayment(payment);
                    Navigator.pop(ctx);
                    _loadData();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Recorded Rs ${amount.toStringAsFixed(0)} payment from ${customer.name}.',
                        ),
                        backgroundColor: AppColors.success,
                      ),
                    );
                  }
                },
                icon: Icon(Icons.check_circle_rounded, size: 18),
                label: Text('Record Vasooli'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.success,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showDueReminderDialog(Customer customer) {
    final shopName = ShopProfileService().shopName;
    final message =
        "Assalam-o-Alaikum ${customer.name} sahab,\n\nUmeed hai aap khairiyat se honge. Aap ki taraf $shopName ka kul baqaya Rs ${customer.outstandingBalance.toStringAsFixed(0)} wajib-ul-ada (Due) hai.\n\nBaraye meherbani jald az jald payment clear farma dein. Shukriya!\n\nRegards,\n$shopName";

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Text(
              'Udhaar Payment Reminder',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Customer: ${customer.name} • Phone: ${customer.phone ?? "N/A"}',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              SizedBox(height: 10),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: SelectableText(
                  message,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Close')),
          ElevatedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: message));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Reminder copied to clipboard.',
                  ),
                  backgroundColor: AppColors.secondary,
                ),
              );
            },
            icon: Icon(Icons.copy_rounded, size: 16),
            label: Text('Copy Message for WhatsApp / SMS'),
          ),
        ],
      ),
    );
  }

  void _showCustomerLedger(Customer customer) async {
    final payments = await _customerRepo.getCustomerPayments(customer.id!);
    final customerSales = _allSales
        .where(
          (s) =>
              s.customerId == customer.id ||
              (s.customerName != null &&
                  s.customerName!.toLowerCase() == customer.name.toLowerCase()),
        )
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: EdgeInsets.all(16),
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.person_pin_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  customer.name,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ],
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: customer.outstandingBalance > 0
                    ? AppColors.dangerLight
                    : AppColors.successLight,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Udhaar Due: Rs ${customer.outstandingBalance.toStringAsFixed(0)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: customer.outstandingBalance > 0
                      ? AppColors.danger
                      : AppColors.success,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 600, maxHeight: 500),
          child: DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  labelColor: AppColors.primary,
                  indicatorColor: AppColors.primary,
                  tabs: [
                    Tab(text: 'Purchases / Bills (${customerSales.length})'),
                    Tab(text: 'Payment History (Vasooli) (${payments.length})'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      // Sales History
                      customerSales.isEmpty
                          ? Center(
                              child: Text(
                                'No purchase records found',
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            )
                          : ListView.builder(
                              itemCount: customerSales.length,
                              itemBuilder: (context, idx) {
                                final s = customerSales[idx];
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    '${s.productName} • ${s.saleDate.day}/${s.saleDate.month}/${s.saleDate.year}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Mode: ${s.paymentMethod} • Status: ${s.paymentStatus}',
                                  ),
                                  trailing: Text(
                                    'Rs ${s.totalAmount.toStringAsFixed(0)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                );
                              },
                            ),
                      // Payments History
                      payments.isEmpty
                          ? Center(
                              child: Text(
                                'No payment records recorded yet',
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            )
                          : ListView.builder(
                              itemCount: payments.length,
                              itemBuilder: (context, idx) {
                                final p = payments[idx];
                                return ListTile(
                                  dense: true,
                                  leading: Icon(
                                    Icons.check_circle_rounded,
                                    color: AppColors.success,
                                    size: 20,
                                  ),
                                  title: Text(
                                    'Received Rs ${p.amount.toStringAsFixed(0)} via ${p.paymentMethod}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.success,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${p.paymentDate.day}/${p.paymentDate.month}/${p.paymentDate.year} • ${p.notes ?? ""}',
                                  ),
                                );
                              },
                            ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('Close')),
          if (customer.outstandingBalance > 0) ...[
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                _openReceivePaymentDialog(customer);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.success,
              ),
              child: Text('Receive Vasooli'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final udhaarCustomers = _customers
        .where((c) => c.outstandingBalance > 0)
        .length;

    return ResponsiveScaffold(
      title: 'Customer & Udhaar (Khata) Management',
      currentRoute: '/customers',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadData,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddCustomerDialog(),
        icon: Icon(Icons.person_add_rounded),
        label: Text('Add Customer'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Top KPI Summary Header
                Container(
                  padding: EdgeInsets.all(16),
                  color: Colors.white,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _buildSummaryBox(
                            'Total Outstanding Udhaar',
                            'Rs ${_totalUdhaar.toStringAsFixed(0)}',
                            AppColors.danger,
                            Icons.account_balance_wallet_rounded,
                          ),
                          SizedBox(width: 10),
                          _buildSummaryBox(
                            'Udhaar Customers',
                            '$udhaarCustomers',
                            AppColors.warning,
                            Icons.warning_amber_rounded,
                          ),
                          SizedBox(width: 10),
                          _buildSummaryBox(
                            'Total Registered',
                            '${_customers.length}',
                            AppColors.primary,
                            Icons.people_rounded,
                          ),
                        ],
                      ),
                      SizedBox(height: 14),

                      // Search & Quick Filter Row
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: (val) {
                                _searchQuery = val;
                                _applyFilters();
                              },
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                hintText:
                                    'Search customer by name, phone or address...',
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: AppColors.primary,
                                ),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 12),
                          Wrap(
                            spacing: 6,
                            children: [
                              _buildFilterChip(
                                'all',
                                'All (${_customers.length})',
                              ),
                              _buildFilterChip(
                                'udhaar',
                                'Udhaar Due ($udhaarCustomers)',
                              ),
                              _buildFilterChip(
                                'cleared',
                                'Cleared (${_customers.length - udhaarCustomers})',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                Divider(height: 1, color: AppColors.cardBorder),

                // Customer List
                Expanded(
                  child: _filteredCustomers.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.person_search_rounded,
                                size: 56,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No customers found',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: () => _openAddCustomerDialog(),
                                icon: Icon(Icons.person_add_rounded),
                                label: Text('Add First Customer'),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.all(16),
                          itemCount: _filteredCustomers.length,
                          itemBuilder: (context, idx) =>
                              _buildCustomerCard(_filteredCustomers[idx]),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildSummaryBox(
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
            Icon(icon, color: color, size: 20),
            SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSelected = _selectedFilter == key;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected ? Colors.white : AppColors.textPrimary,
        ),
      ),
      selected: isSelected,
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceSubtle,
      onSelected: (_) {
        setState(() => _selectedFilter = key);
        _applyFilters();
      },
    );
  }

  Widget _buildCustomerCard(Customer customer) {
    final hasUdhaar = customer.outstandingBalance > 0;

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasUdhaar
              ? AppColors.danger.withValues(alpha: 0.3)
              : AppColors.cardBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showCustomerLedger(customer),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: hasUdhaar
                      ? AppColors.dangerLight
                      : AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(
                    customer.name.isNotEmpty
                        ? customer.name[0].toUpperCase()
                        : 'C',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 20,
                      color: hasUdhaar ? AppColors.danger : AppColors.primary,
                    ),
                  ),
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
                          customer.name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (hasUdhaar) ...[
                          SizedBox(width: 8),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.dangerLight,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'UDHAAR PENDING',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Phone: ${customer.phone ?? "N/A"} • ${customer.address ?? "No address recorded"}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      'Total Spent: Rs ${customer.totalSpent.toStringAsFixed(0)}',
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
                    'Balance Due:',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    'Rs ${customer.outstandingBalance.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: hasUdhaar ? AppColors.danger : AppColors.success,
                    ),
                  ),
                ],
              ),
              SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasUdhaar) ...[
                    ElevatedButton(
                      onPressed: () => _openReceivePaymentDialog(customer),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        textStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      child: Text('Vasooli'),
                    ),
                    SizedBox(width: 6),
                    IconButton(
                      icon: Icon(
                        Icons.share_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      tooltip: 'Send Payment Reminder',
                      onPressed: () => _showDueReminderDialog(customer),
                    ),
                  ],
                  IconButton(
                    icon: Icon(
                      Icons.edit_rounded,
                      color: AppColors.textSecondary,
                      size: 18,
                    ),
                    tooltip: 'Edit Profile',
                    onPressed: () => _openAddCustomerDialog(customer: customer),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
