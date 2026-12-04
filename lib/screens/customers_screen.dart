import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/customer_repository.dart';
import '../database/sale_repository.dart';
import '../models/customer_model.dart';
import '../models/dashboard_models.dart';
import '../models/sale_model.dart';
import '../services/shop_profile_service.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/responsive_scaffold.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen>
    with AppShellTabRefreshMixin<CustomersScreen> {
  @override
  String get shellTabRoute => '/customers';

  @override
  void onShellTabRefreshed() => _loadData(showFullLoader: false);
  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  final CustomerRepository _customerRepo = CustomerRepository();
  final SaleRepository _saleRepo = SaleRepository();
  final TextEditingController _searchController = TextEditingController();

  List<Customer> _customers = [];
  List<Customer> _filteredCustomers = [];
  List<Sale> _allSales = [];
  Map<int, DateTime> _lastSaleByCustomerId = {};
  Map<String, DateTime> _lastSaleByCustomerName = {};

  bool _isLoading = true;
  String _selectedFilter = 'all'; // all, udhaar, cleared
  String _searchQuery = '';
  double _totalUdhaar = 0.0;

  @override
  void initState() {
    super.initState();
    _loadData(showFullLoader: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _searchQuery.trim().isNotEmpty || _selectedFilter != 'all';

  void _resetFilters() {
    _searchController.clear();
    _searchQuery = '';
    _selectedFilter = 'all';
    _applyFilters();
  }

  Future<void> _loadData({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final results = await Future.wait<dynamic>([
        _customerRepo.getAllCustomers(),
        _customerRepo.getTotalUdhaarBalance(),
        _saleRepo.getAllSales(),
      ]);

      if (!mounted) return;
      final customers = results[0] as List<Customer>;
      final totalUdhaar = results[1] as double;
      final sales = results[2] as List<Sale>;

      // Precompute latest sale date per customer (sales are ordered sale_date DESC)
      final lastById = <int, DateTime>{};
      final lastByName = <String, DateTime>{};
      for (final sale in sales) {
        if (sale.customerId != null) {
          final existing = lastById[sale.customerId!];
          if (existing == null || sale.saleDate.isAfter(existing)) {
            lastById[sale.customerId!] = sale.saleDate;
          }
        }
        final nameKey = sale.customerName?.trim().toLowerCase();
        if (nameKey != null && nameKey.isNotEmpty) {
          final existing = lastByName[nameKey];
          if (existing == null || sale.saleDate.isAfter(existing)) {
            lastByName[nameKey] = sale.saleDate;
          }
        }
      }

      setState(() {
        _customers = customers;
        _totalUdhaar = totalUdhaar;
        _allSales = sales;
        _lastSaleByCustomerId = lastById;
        _lastSaleByCustomerName = lastByName;
        _isLoading = false;
      });

      _applyFilters();
    } catch (e) {
      debugPrint('Error loading customers: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  DateTime? _lastTransactionDate(Customer customer) {
    DateTime? latest;
    if (customer.id != null) {
      latest = _lastSaleByCustomerId[customer.id!];
    }
    final byName = _lastSaleByCustomerName[customer.name.trim().toLowerCase()];
    if (byName != null && (latest == null || byName.isAfter(latest))) {
      latest = byName;
    }
    return latest;
  }

  void _applyFilters() {
    final q = _searchQuery.trim().toLowerCase();
    setState(() {
      _filteredCustomers = _customers.where((c) {
        final matchesSearch =
            q.isEmpty ||
            c.name.toLowerCase().contains(q) ||
            (c.phone?.toLowerCase() ?? '').contains(q) ||
            (c.address?.toLowerCase() ?? '').contains(q);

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

  void _setFilter(String filterKey) {
    if (_selectedFilter == filterKey) return;
    _selectedFilter = filterKey;
    _applyFilters();
  }

  // ---------------------------------------------------------------------------
  // Customer Add / Edit, Payment, Reminder & Details Dialogs
  // ---------------------------------------------------------------------------

  Widget _buildFieldLabel(String label, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          if (required)
            const Text(
              ' *',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.danger,
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _customerInputDecoration({
    required String hintText,
    required IconData icon,
    String? prefixText,
    String? errorText,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
      prefixIcon: Icon(icon, size: 17, color: AppColors.textMuted),
      prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
      errorText: errorText,
      errorStyle: const TextStyle(fontSize: 11.5),
      isDense: true,
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
      ),
    );
  }

  Future<void> _openAddCustomerDialog({Customer? customer}) async {
    final isEdit = customer != null;
    final nameCtrl = TextEditingController(text: customer?.name ?? '');
    final phoneCtrl = TextEditingController(text: customer?.phone ?? '');
    final emailCtrl = TextEditingController(text: customer?.email ?? '');
    final addrCtrl = TextEditingController(text: customer?.address ?? '');
    final balanceCtrl = TextEditingController(
      text: customer != null
          ? customer.outstandingBalance.toStringAsFixed(0)
          : '0',
    );
    String? nameError;
    String? balanceError;
    String? submitError;
    bool isSubmitting = false;

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> handleSave() async {
            if (isSubmitting) return;
            final trimmedName = nameCtrl.text.trim();
            final rawBalance = balanceCtrl.text.trim();

            String? nextNameError;
            String? nextBalanceError;
            double openingBalance = 0.0;

            if (trimmedName.isEmpty) {
              nextNameError = 'Full name is required.';
            }

            if (!isEdit && rawBalance.isNotEmpty) {
              final parsed = double.tryParse(rawBalance);
              if (parsed == null || parsed < 0) {
                nextBalanceError = 'Enter a valid non-negative amount.';
              } else {
                openingBalance = parsed;
              }
            }

            if (nextNameError != null || nextBalanceError != null) {
              setDialogState(() {
                nameError = nextNameError;
                balanceError = nextBalanceError;
                submitError = null;
              });
              return;
            }

            setDialogState(() {
              isSubmitting = true;
              nameError = null;
              balanceError = null;
              submitError = null;
            });

            try {
              if (customer == null) {
                final newCust = Customer(
                  name: trimmedName,
                  phone: phoneCtrl.text.trim().isNotEmpty
                      ? phoneCtrl.text.trim()
                      : null,
                  email: emailCtrl.text.trim().isNotEmpty
                      ? emailCtrl.text.trim()
                      : null,
                  address: addrCtrl.text.trim().isNotEmpty
                      ? addrCtrl.text.trim()
                      : null,
                  outstandingBalance: openingBalance,
                );
                await _customerRepo.addCustomer(newCust);
              } else {
                customer.name = trimmedName;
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

              if (!ctx.mounted) return;
              Navigator.pop(ctx, true);
            } catch (e) {
              debugPrint('Error saving customer: $e');
              if (!ctx.mounted) return;
              setDialogState(() {
                isSubmitting = false;
                submitError = 'Unable to save customer. Please try again.';
              });
            }
          }

          return Dialog(
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
              side: const BorderSide(color: AppColors.cardBorder),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusMd,
                            ),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Icon(
                            isEdit
                                ? Icons.edit_outlined
                                : Icons.person_add_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEdit ? 'Edit Customer' : 'Add Customer',
                                style: const TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.secondary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isEdit
                                    ? 'Update customer profile and contact information.'
                                    : 'Enter customer details to create an account.',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 19,
                            color: AppColors.textSecondary,
                          ),
                          tooltip: 'Close',
                          visualDensity: VisualDensity.compact,
                          onPressed: isSubmitting
                              ? null
                              : () => Navigator.pop(ctx, false),
                        ),
                      ],
                    ),
                  ),

                  const Divider(height: 1, color: AppColors.cardBorder),

                  // Form Body
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (submitError != null) ...[
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 12),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.dangerLight,
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusSm,
                                ),
                                border: Border.all(
                                  color: AppColors.danger.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                              ),
                              child: Text(
                                submitError!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.danger,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],

                          // Full Name *
                          _buildFieldLabel('Full Name', required: true),
                          TextField(
                            controller: nameCtrl,
                            autofocus: true,
                            enabled: !isSubmitting,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) {
                              if (nameError != null) {
                                setDialogState(() => nameError = null);
                              }
                            },
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: _customerInputDecoration(
                              hintText: 'Enter customer full name',
                              icon: Icons.person_outline_rounded,
                              errorText: nameError,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Phone Number
                          _buildFieldLabel('Phone Number'),
                          TextField(
                            controller: phoneCtrl,
                            enabled: !isSubmitting,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: _customerInputDecoration(
                              hintText: 'Enter phone or WhatsApp number',
                              icon: Icons.phone_outlined,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Email Address
                          _buildFieldLabel('Email Address'),
                          TextField(
                            controller: emailCtrl,
                            enabled: !isSubmitting,
                            textInputAction: TextInputAction.next,
                            keyboardType: TextInputType.emailAddress,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: _customerInputDecoration(
                              hintText: 'Enter email address (optional)',
                              icon: Icons.mail_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Address / Area
                          _buildFieldLabel('Address / Area'),
                          TextField(
                            controller: addrCtrl,
                            enabled: !isSubmitting,
                            textInputAction: isEdit
                                ? TextInputAction.done
                                : TextInputAction.next,
                            onSubmitted: isEdit ? (_) => handleSave() : null,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: _customerInputDecoration(
                              hintText:
                                  'Enter customer address or area (optional)',
                              icon: Icons.location_on_outlined,
                            ),
                          ),

                          // Opening Balance (Create Only)
                          if (!isEdit) ...[
                            const SizedBox(height: 12),
                            _buildFieldLabel('Opening Balance'),
                            TextField(
                              controller: balanceCtrl,
                              enabled: !isSubmitting,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => handleSave(),
                              onChanged: (_) {
                                if (balanceError != null) {
                                  setDialogState(() => balanceError = null);
                                }
                              },
                              inputFormatters: _decimalFormatters,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                              decoration: _customerInputDecoration(
                                hintText: '0',
                                icon: Icons.account_balance_wallet_outlined,
                                prefixText: '${AppStrings.currency} ',
                                errorText: balanceError,
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Enter any amount the customer already owes. Leave 0 if there is no outstanding balance.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const Divider(height: 1, color: AppColors.cardBorder),

                  // Footer
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: isSubmitting
                              ? null
                              : () => Navigator.pop(ctx, false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            side: const BorderSide(color: AppColors.cardBorder),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            minimumSize: const Size(0, 36),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                            ),
                          ),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: isSubmitting ? null : handleSave,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: AppColors.primary
                                .withValues(alpha: 0.6),
                            disabledForegroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 10,
                            ),
                            minimumSize: const Size(0, 36),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusSm,
                              ),
                            ),
                          ),
                          child: isSubmitting
                              ? const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Saving...',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                )
                              : const Text(
                                  'Save Customer',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    addrCtrl.dispose();
    balanceCtrl.dispose();

    if (saved == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _openReceivePaymentDialog(Customer customer) async {
    final amountCtrl = TextEditingController(
      text: customer.outstandingBalance.toStringAsFixed(0),
    );
    final notesCtrl = TextEditingController(text: 'Payment received');
    String paymentMethod = 'Cash';
    String? amountError;

    final recordedAmount = await showDialog<double?>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg),
            ),
            title: const Row(
              children: [
                Icon(
                  Icons.payments_outlined,
                  color: AppColors.success,
                  size: 20,
                ),
                SizedBox(width: 8),
                Text('Record Payment', style: AppTheme.cardTitleStyle),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                customer.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const Text(
                                'Outstanding Balance',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          DashboardFormatters.currency(
                            customer.outstandingBalance,
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: AppColors.danger,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: amountCtrl,
                    autofocus: true,
                    inputFormatters: _decimalFormatters,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount Received (${AppStrings.currency}) *',
                      prefixText: '${AppStrings.currency} ',
                      errorText: amountError,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: paymentMethod,
                    decoration: const InputDecoration(
                      labelText: 'Payment Method',
                    ),
                    items:
                        const [
                              'Cash',
                              'Bank Transfer',
                              'Online / JazzCash / Easypaisa',
                            ]
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(
                                  m,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => paymentMethod = val);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Notes / Receipt Reference',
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
              ElevatedButton.icon(
                onPressed: () async {
                  final amount = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                  if (amount <= 0) {
                    setModalState(
                      () => amountError = 'Enter an amount greater than 0.',
                    );
                    return;
                  }
                  if (customer.id != null) {
                    final payment = CustomerPayment(
                      customerId: customer.id!,
                      amount: amount,
                      paymentMethod: paymentMethod,
                      notes: notesCtrl.text.trim(),
                    );
                    await _customerRepo.recordPayment(payment);
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx, amount);
                  }
                },
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text('Record Payment'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );

    amountCtrl.dispose();
    notesCtrl.dispose();

    if (recordedAmount != null && mounted) {
      await _loadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recorded ${DashboardFormatters.currency(recordedAmount)} payment from ${customer.name}.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  void _showDueReminderDialog(Customer customer) {
    final shopName = ShopProfileService().shopName;
    final message =
        'Hello ${customer.name},\n\nThis is a friendly reminder that an outstanding balance of ${DashboardFormatters.currency(customer.outstandingBalance)} is due at $shopName.\n\nPlease clear the balance at your earliest convenience. Thank you!\n\nRegards,\n$shopName';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.notifications_none_rounded,
              color: AppColors.primary,
              size: 20,
            ),
            SizedBox(width: 8),
            Text('Payment Reminder', style: AppTheme.cardTitleStyle),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${customer.name} • Phone: ${customer.phone ?? '—'}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: AppTheme.subtlePanelDecoration(),
                child: SelectableText(
                  message,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: message));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Reminder copied to clipboard.'),
                  backgroundColor: AppColors.secondary,
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 15),
            label: const Text('Copy Message'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCustomerLedger(Customer customer) async {
    if (customer.id == null) return;
    final payments = await _customerRepo.getCustomerPayments(customer.id!);
    if (!mounted) return;

    final customerSales = _allSales
        .where(
          (s) =>
              s.customerId == customer.id ||
              (s.customerName != null &&
                  s.customerName!.toLowerCase() == customer.name.toLowerCase()),
        )
        .toList();

    final hasDue = customer.outstandingBalance > 0;
    final contactParts = <String>[
      if (customer.phone != null && customer.phone!.trim().isNotEmpty)
        customer.phone!.trim(),
      if (customer.address != null && customer.address!.trim().isNotEmpty)
        customer.address!.trim(),
    ];
    final contactSummary = contactParts.isEmpty
        ? 'No contact details recorded'
        : contactParts.join(' • ');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
        contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: AppColors.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    contactSummary,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: hasDue ? AppColors.dangerLight : AppColors.successLight,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                hasDue
                    ? 'Due: ${DashboardFormatters.currency(customer.outstandingBalance)}'
                    : 'Settled',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                  color: hasDue ? AppColors.danger : AppColors.success,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 460),
          child: DefaultTabController(
            length: 2,
            child: Column(
              children: [
                TabBar(
                  labelColor: AppColors.primary,
                  unselectedLabelColor: AppColors.textSecondary,
                  indicatorColor: AppColors.primary,
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                  tabs: [
                    Tab(text: 'Sales / Bills (${customerSales.length})'),
                    Tab(text: 'Payment History (${payments.length})'),
                  ],
                ),
                const Divider(height: 1, color: AppColors.cardBorder),
                Expanded(
                  child: TabBarView(
                    children: [
                      // Sales History
                      customerSales.isEmpty
                          ? const Center(
                              child: Text(
                                'No sales records found for this customer.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              itemCount: customerSales.length,
                              separatorBuilder: (_, __) => const Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                              itemBuilder: (context, idx) {
                                final s = customerSales[idx];
                                return ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  title: Text(
                                    s.productName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5,
                                      color: AppColors.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${_dateFmt.format(s.saleDate)} • ${s.paymentMethod == 'Bank' ? 'Bank Transfer' : s.paymentMethod} • ${s.paymentStatus == 'Udhaar' ? 'Unpaid' : (s.paymentStatus == 'Partial' ? 'Partially Paid' : s.paymentStatus)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  trailing: Text(
                                    DashboardFormatters.currency(s.totalAmount),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                      color: AppColors.textPrimary,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                      // Payment History
                      payments.isEmpty
                          ? const Center(
                              child: Text(
                                'No payment records recorded yet.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              itemCount: payments.length,
                              separatorBuilder: (_, __) => const Divider(
                                height: 1,
                                color: AppColors.cardBorder,
                              ),
                              itemBuilder: (context, idx) {
                                final p = payments[idx];
                                return ListTile(
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  leading: const Icon(
                                    Icons.check_circle_outline_rounded,
                                    color: AppColors.success,
                                    size: 18,
                                  ),
                                  title: Text(
                                    'Received ${DashboardFormatters.currency(p.amount)} via ${p.paymentMethod}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5,
                                      color: AppColors.success,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${_dateFmt.format(p.paymentDate)}${p.notes != null && p.notes!.trim().isNotEmpty ? ' • ${p.notes!.trim()}' : ''}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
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
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (hasDue) ...[
            OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _showDueReminderDialog(customer);
              },
              icon: const Icon(Icons.notifications_none_rounded, size: 15),
              label: const Text('Reminder'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _openReceivePaymentDialog(customer);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.payments_outlined, size: 15),
              label: const Text('Record Payment'),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Page Header, Summary Cards, Toolbar & Desktop Table
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= 900;
    final AppShellScope? shell = AppShellScope.maybeOf(context);

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.cardBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          if (!isWide) ...[
            IconButton(
              icon: const Icon(
                Icons.menu_rounded,
                color: AppColors.textPrimary,
              ),
              tooltip: 'Open Navigation',
              onPressed: () {
                if (shell != null) {
                  shell.openDrawer();
                } else {
                  Scaffold.maybeOf(context)?.openDrawer();
                }
              },
            ),
            const SizedBox(width: 4),
          ],
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customers & Balances',
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.25,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1.5),
                Text(
                  'Manage customer accounts, balances and payments.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: () => _openAddCustomerDialog(),
            icon: const Icon(Icons.person_add_outlined, size: 16),
            label: const Text('Add Customer'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard({
    required String label,
    required String value,
    String? subtitle,
    required Color valueColor,
    required Color iconColor,
    required Color iconBg,
    required IconData icon,
    VoidCallback? onTap,
  }) {
    return _CustomerSummaryCard(
      label: label,
      value: value,
      subtitle: subtitle,
      valueColor: valueColor,
      iconColor: iconColor,
      iconBg: iconBg,
      icon: icon,
      onTap: onTap,
    );
  }

  Widget _buildFilterButton(String key, String label, int count) {
    final active = _selectedFilter == key;
    return InkWell(
      onTap: () => _setFilter(key),
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: active ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final bool hasNoCustomers = _customers.isEmpty;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          decoration: AppTheme.cardDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Icon(
                  hasNoCustomers
                      ? Icons.people_outline_rounded
                      : Icons.search_off_rounded,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                hasNoCustomers
                    ? 'No Customers Yet'
                    : 'No Matching Customers Found',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasNoCustomers
                    ? 'Add your first customer to manage their accounts and payments.'
                    : 'Try changing your search or filter.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
              if (!hasNoCustomers) ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _resetFilters,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Clear Filters'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    side: const BorderSide(color: AppColors.cardBorder),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    minimumSize: const Size(0, 34),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomersTable() {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidth = constraints.maxWidth < 880
              ? 880.0
              : constraints.maxWidth;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  // Table Header
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: const BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      border: Border(
                        bottom: BorderSide(
                          color: AppColors.cardBorder,
                          width: 1,
                        ),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Expanded(
                          flex: 25,
                          child: Text(
                            'CUSTOMER NAME',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text(
                            'PHONE NUMBER',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 17,
                          child: Text(
                            'OUTSTANDING BALANCE',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 15,
                          child: Padding(
                            padding: EdgeInsets.only(left: 16),
                            child: Text(
                              'LAST TRANSACTION',
                              style: AppTheme.tableHeaderStyle,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'ACCOUNT STATUS',
                            textAlign: TextAlign.center,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: Text(
                            'ACTIONS',
                            textAlign: TextAlign.right,
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Table Rows
                  Expanded(
                    child: ListView.separated(
                      itemCount: _filteredCustomers.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: AppColors.cardBorder),
                      itemBuilder: (context, idx) {
                        return _buildCustomerRow(_filteredCustomers[idx]);
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCustomerRow(Customer customer) {
    final hasDue = customer.outstandingBalance > 0;
    final lastTx = _lastTransactionDate(customer);
    final secondaryDetail =
        (customer.address != null && customer.address!.trim().isNotEmpty)
        ? customer.address!.trim()
        : (customer.email != null && customer.email!.trim().isNotEmpty)
        ? customer.email!.trim()
        : null;

    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: () => _showCustomerLedger(customer),
        hoverColor: AppColors.surfaceSubtle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              // Customer Name
              Expanded(
                flex: 25,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      customer.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (secondaryDetail != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        secondaryDetail,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),

              // Phone Number
              Expanded(
                flex: 16,
                child: Text(
                  (customer.phone != null && customer.phone!.trim().isNotEmpty)
                      ? customer.phone!.trim()
                      : '—',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Outstanding Balance
              Expanded(
                flex: 17,
                child: Text(
                  DashboardFormatters.currency(customer.outstandingBalance),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: hasDue ? AppColors.danger : AppColors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Last Transaction
              Expanded(
                flex: 15,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Text(
                    lastTx != null
                        ? _dateFmt.format(lastTx)
                        : 'No transactions',
                    style: TextStyle(
                      fontSize: 12,
                      color: lastTx != null
                          ? AppColors.textSecondary
                          : AppColors.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Account Status
              Expanded(
                flex: 13,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: hasDue
                          ? AppColors.dangerLight
                          : AppColors.successLight,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 5.5,
                          height: 5.5,
                          decoration: BoxDecoration(
                            color: hasDue
                                ? AppColors.danger
                                : AppColors.success,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          hasDue ? 'With Balance' : 'No Balance',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: hasDue
                                ? AppColors.danger
                                : AppColors.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Actions (View Details, Edit Customer, Record Payment)
              SizedBox(
                width: 120,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'View Details',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _showCustomerLedger(customer),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'Edit Customer',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () =>
                          _openAddCustomerDialog(customer: customer),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: Icon(
                        Icons.payments_outlined,
                        size: 18,
                        color: hasDue
                            ? AppColors.success
                            : AppColors.textMuted.withValues(alpha: 0.45),
                      ),
                      tooltip: hasDue ? 'Record Payment' : 'Account settled',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: hasDue
                          ? () => _openReceivePaymentDialog(customer)
                          : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final udhaarCustomers = _customers
        .where((c) => c.outstandingBalance > 0)
        .length;
    final settledCustomers = _customers.length - udhaarCustomers;

    return ResponsiveScaffold(
      title: 'Customers & Balances',
      currentRoute: '/customers',
      showAppBar: false,
      customHeader: _buildPageHeader(context),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Column(
                children: [
                  // 2. Three Consistent Equal-Height Summary Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildSummaryCard(
                          label: 'Outstanding Balance',
                          value: DashboardFormatters.currency(_totalUdhaar),
                          subtitle: 'Total unpaid amount',
                          valueColor: _totalUdhaar > 0
                              ? AppColors.danger
                              : AppColors.secondary,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.account_balance_wallet_outlined,
                          onTap: () => _setFilter('udhaar'),
                        ),
                        _buildSummaryCard(
                          label: 'Customers with Balance',
                          value: '$udhaarCustomers',
                          valueColor: udhaarCustomers > 0
                              ? AppColors.warning
                              : AppColors.secondary,
                          iconColor: udhaarCustomers > 0
                              ? AppColors.warning
                              : AppColors.secondary,
                          iconBg: udhaarCustomers > 0
                              ? AppColors.warningLight
                              : AppColors.surfaceSubtle,
                          icon: Icons.schedule_outlined,
                          onTap: () => _setFilter('udhaar'),
                        ),
                        _buildSummaryCard(
                          label: 'Total Customers',
                          value: '${_customers.length}',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.people_outline_rounded,
                          onTap: () => _setFilter('all'),
                        ),
                      ];

                      if (constraints.maxWidth >= 680) {
                        return IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (int i = 0; i < cards.length; i++) ...[
                                Expanded(child: cards[i]),
                                if (i < cards.length - 1)
                                  const SizedBox(width: 12),
                              ],
                            ],
                          ),
                        );
                      }

                      return Column(
                        children: [
                          cards[0],
                          const SizedBox(height: 10),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: cards[1]),
                                const SizedBox(width: 10),
                                Expanded(child: cards[2]),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 12),

                  // 3. Single Clean Search & Filter Toolbar
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: AppTheme.cardDecoration(),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final searchField = SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _searchController,
                            textAlignVertical: TextAlignVertical.center,
                            onChanged: (val) {
                              _searchQuery = val;
                              _applyFilters();
                            },
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12.5,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText:
                                  'Search by customer name or phone number...',
                              hintStyle: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textMuted,
                              ),
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: AppColors.textMuted,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 36,
                              ),
                              suffixIcon: _searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 15,
                                      ),
                                      tooltip: 'Clear search',
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      onPressed: () {
                                        _searchController.clear();
                                        _searchQuery = '';
                                        _applyFilters();
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: AppColors.background,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 0,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusMd,
                                ),
                                borderSide: const BorderSide(
                                  color: AppColors.cardBorder,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusMd,
                                ),
                                borderSide: const BorderSide(
                                  color: AppColors.cardBorder,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusMd,
                                ),
                                borderSide: const BorderSide(
                                  color: AppColors.primary,
                                  width: 1.4,
                                ),
                              ),
                            ),
                          ),
                        );

                        final filterGroup = Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _buildFilterButton(
                              'all',
                              'All Customers',
                              _customers.length,
                            ),
                            _buildFilterButton(
                              'udhaar',
                              'With Balance',
                              udhaarCustomers,
                            ),
                            _buildFilterButton(
                              'cleared',
                              'No Balance',
                              settledCustomers,
                            ),
                            if (_hasActiveFilters)
                              TextButton(
                                onPressed: _resetFilters,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.primaryDark,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  minimumSize: const Size(0, 32),
                                ),
                                child: const Text(
                                  'Clear',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        );

                        if (constraints.maxWidth >= 780) {
                          return Row(
                            children: [
                              Expanded(child: searchField),
                              const SizedBox(width: 12),
                              filterGroup,
                            ],
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            searchField,
                            const SizedBox(height: 10),
                            filterGroup,
                          ],
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 4 & 5. Customer Records Table or Clean Empty State
                  Expanded(
                    child: _filteredCustomers.isEmpty
                        ? _buildEmptyState()
                        : _buildCustomersTable(),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Interactive KPI card with neutral resting border and subtle hover/focus outline.
class _CustomerSummaryCard extends StatefulWidget {
  final String label;
  final String value;
  final String? subtitle;
  final Color valueColor;
  final Color iconColor;
  final Color iconBg;
  final IconData icon;
  final VoidCallback? onTap;

  const _CustomerSummaryCard({
    required this.label,
    required this.value,
    this.subtitle,
    required this.valueColor,
    required this.iconColor,
    required this.iconBg,
    required this.icon,
    this.onTap,
  });

  @override
  State<_CustomerSummaryCard> createState() => _CustomerSummaryCardState();
}

class _CustomerSummaryCardState extends State<_CustomerSummaryCard> {
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final bool highlight = _isHovered || _isFocused;
    final Color borderColor = _isFocused
        ? AppColors.primary
        : (_isHovered ? AppColors.borderStrong : AppColors.cardBorder);

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: AppTheme.cardDecoration(
        hovered: highlight,
        borderColor: borderColor,
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: widget.iconBg,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            ),
            child: Icon(widget.icon, color: widget.iconColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  widget.label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  widget.value,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: widget.valueColor,
                    letterSpacing: -0.25,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle!,
                    style: const TextStyle(
                      fontSize: 11,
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
    );

    if (widget.onTap == null) return content;

    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _isFocused = focused),
      onShowHoverHighlight: (hovered) => setState(() => _isHovered = hovered),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          hoverColor: Colors.transparent,
          child: content,
        ),
      ),
    );
  }
}
