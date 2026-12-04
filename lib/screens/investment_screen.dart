import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/investment_repository.dart';
import '../models/dashboard_models.dart';
import '../models/investment_model.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/custom_date_range_dialog.dart';
import '../widgets/responsive_scaffold.dart';

class InvestmentsScreen extends StatefulWidget {
  const InvestmentsScreen({super.key});

  @override
  State<InvestmentsScreen> createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen>
    with AppShellTabRefreshMixin<InvestmentsScreen> {
  @override
  String get shellTabRoute => '/investments';

  @override
  void onShellTabRefreshed() => _loadInvestments(showFullLoader: false);

  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final DateFormat _shortDateFmt = DateFormat('dd MMM');
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  final InvestmentRepository _investmentRepo = InvestmentRepository();
  final TextEditingController _searchController = TextEditingController();

  /// Financial records visible on this screen (Owner Investment & Operating
  /// Expenses). Stock purchase records remain intact in SQLite and are managed
  /// via Purchases & Suppliers.
  List<Investment> _investments = [];
  List<Investment> _filteredInvestments = [];
  bool _isLoading = true;

  String _selectedTab = 'all'; // all, other, expense
  String _selectedDateFilter = 'all'; // today, week, month, all, custom
  DateTimeRange? _customDateRange;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadInvestments(showFullLoader: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInvestments({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final allInvestments = await _investmentRepo.getAllInvestments();
      if (!mounted) return;

      // Exclude stock purchases from this screen's UI without altering DB data.
      final visibleRecords = allInvestments
          .where((inv) => inv.type != 'product_purchase')
          .toList();

      setState(() {
        _investments = visibleRecords;
        _isLoading = false;
        _recomputeFiltered();
      });
    } catch (e) {
      debugPrint('Error loading investments: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  bool get _hasActiveFilters =>
      _selectedTab != 'all' ||
      _selectedDateFilter != 'all' ||
      _searchQuery.trim().isNotEmpty;

  bool _matchesDateFilter(DateTime date) {
    if (_selectedDateFilter == 'all') return true;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final recordDay = DateTime(date.year, date.month, date.day);

    switch (_selectedDateFilter) {
      case 'today':
        return recordDay == today;
      case 'week':
        final weekStart = today.subtract(const Duration(days: 6));
        return !recordDay.isBefore(weekStart) && !recordDay.isAfter(today);
      case 'month':
        return date.year == now.year && date.month == now.month;
      case 'custom':
        if (_customDateRange == null) return true;
        final start = DateTime(
          _customDateRange!.start.year,
          _customDateRange!.start.month,
          _customDateRange!.start.day,
        );
        final end = DateTime(
          _customDateRange!.end.year,
          _customDateRange!.end.month,
          _customDateRange!.end.day,
        );
        return !recordDay.isBefore(start) && !recordDay.isAfter(end);
      default:
        return true;
    }
  }

  List<Investment> _getDateScopedRecords() {
    if (_selectedDateFilter == 'all') return _investments;
    return _investments
        .where((inv) => _matchesDateFilter(inv.date))
        .toList();
  }

  void _recomputeFiltered() {
    final query = _searchQuery.trim().toLowerCase();
    final dateScoped = _getDateScopedRecords();

    _filteredInvestments = dateScoped.where((inv) {
      if (_selectedTab != 'all' && inv.type != _selectedTab) {
        return false;
      }
      if (query.isNotEmpty) {
        final descMatch = inv.description.toLowerCase().contains(query);
        final notesMatch = (inv.notes ?? '').toLowerCase().contains(query);
        final typeMatch = _formatTypeLabel(inv.type)
            .toLowerCase()
            .contains(query);
        if (!descMatch && !notesMatch && !typeMatch) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  void _selectTab(String tabKey) {
    if (_selectedTab == tabKey) return;
    setState(() {
      _selectedTab = tabKey;
      _recomputeFiltered();
    });
  }

  void _selectDateFilter(String dateKey) {
    setState(() {
      _selectedDateFilter = dateKey;
      if (dateKey != 'custom') {
        _customDateRange = null;
      }
      _recomputeFiltered();
    });
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _selectedTab = 'all';
      _selectedDateFilter = 'all';
      _customDateRange = null;
      _searchQuery = '';
      _recomputeFiltered();
    });
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initialRange =
        _customDateRange ??
        DateTimeRange(
          start: today.subtract(const Duration(days: 6)),
          end: today,
        );

    final picked = await CustomDateRangeDialog.show(
      context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialRange: initialRange,
    );

    if (picked != null && mounted) {
      setState(() {
        _customDateRange = picked;
        _selectedDateFilter = 'custom';
        _recomputeFiltered();
      });
    }
  }

  String _customRangeLabel() {
    if (_selectedDateFilter == 'custom' && _customDateRange != null) {
      final start = _shortDateFmt.format(_customDateRange!.start);
      final end = _shortDateFmt.format(_customDateRange!.end);
      return start == end ? start : '$start – $end';
    }
    return 'Custom Range';
  }

  void _openAddRecord() {
    Navigator.pushNamed(context, '/add_investment').then((_) {
      if (mounted) _loadInvestments();
    });
  }

  String _formatTypeLabel(String type) {
    switch (type) {
      case 'other':
        return 'Owner Investment';
      case 'expense':
        return 'Operating Expense';
      default:
        return type;
    }
  }

  ({Color fg, Color bg}) _typeColors(String type) {
    switch (type) {
      case 'other':
        return (fg: AppColors.primaryDark, bg: AppColors.primaryLight);
      case 'expense':
        return (fg: AppColors.warning, bg: AppColors.warningLight);
      default:
        return (fg: AppColors.textSecondary, bg: AppColors.surfaceSubtle);
    }
  }

  // ---------------------------------------------------------------------------
  // View, Edit & Delete Record Dialogs (Using Existing InvestmentRepository)
  // ---------------------------------------------------------------------------

  void _showInvestmentDetailDialog(Investment investment) {
    final badge = _typeColors(investment.type);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: const BorderSide(color: AppColors.cardBorder),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Financial Record Details',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.secondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _dateFmt.format(investment.date),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _buildTypeBadge(investment.type, badge),
                    const SizedBox(width: 6),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 19,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'Close',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.cardBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _detailRow('Description', investment.description),
                    const SizedBox(height: 10),
                    _detailRow('Category', _formatTypeLabel(investment.type)),
                    const SizedBox(height: 10),
                    _detailRow('Date', _dateFmt.format(investment.date)),
                    const SizedBox(height: 10),
                    _detailRow(
                      'Amount',
                      DashboardFormatters.currency(investment.amount),
                      isBold: true,
                      valueColor: AppColors.secondary,
                    ),
                    if (investment.notes != null &&
                        investment.notes!.trim().isNotEmpty) ...[
                      const Divider(height: 22, color: AppColors.cardBorder),
                      const Text(
                        'Notes',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        investment.notes!.trim(),
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textPrimary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.cardBorder),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openEditInvestmentDialog(investment);
                      },
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('Edit'),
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

  Widget _detailRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 118,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              color: valueColor ?? AppColors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openEditInvestmentDialog(Investment investment) async {
    if (investment.id == null) return;

    final descCtrl = TextEditingController(text: investment.description);
    final amountCtrl = TextEditingController(
      text: investment.amount == investment.amount.roundToDouble()
          ? investment.amount.toStringAsFixed(0)
          : investment.amount.toStringAsFixed(2),
    );
    final notesCtrl = TextEditingController(text: investment.notes ?? '');

    const supportedTypes = ['other', 'expense'];
    String selectedType = supportedTypes.contains(investment.type)
        ? investment.type
        : 'other';

    String? descError;
    String? amountError;
    bool isSaving = false;

    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> handleUpdate() async {
            if (isSaving) return;
            final desc = descCtrl.text.trim();
            final parsedAmount = double.tryParse(amountCtrl.text.trim());

            String? nextDescErr;
            String? nextAmtErr;
            if (desc.isEmpty) nextDescErr = 'Description is required.';
            if (parsedAmount == null || parsedAmount <= 0) {
              nextAmtErr = 'Enter a valid amount greater than 0.';
            }

            if (nextDescErr != null || nextAmtErr != null) {
              setDialogState(() {
                descError = nextDescErr;
                amountError = nextAmtErr;
              });
              return;
            }

            setDialogState(() {
              isSaving = true;
              descError = null;
              amountError = null;
            });

            try {
              final updatedInv = Investment(
                id: investment.id,
                description: desc,
                amount: parsedAmount!,
                type: selectedType,
                productId: investment.productId,
                productName: investment.productName,
                date: investment.date,
                notes: notesCtrl.text.trim().isNotEmpty
                    ? notesCtrl.text.trim()
                    : null,
              );
              await _investmentRepo.updateInvestment(updatedInv);
              if (!ctx.mounted) return;
              Navigator.pop(ctx, true);
            } catch (e) {
              debugPrint('Error updating financial record: $e');
              if (!ctx.mounted) return;
              setDialogState(() => isSaving = false);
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
              constraints: const BoxConstraints(maxWidth: 500),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                          ),
                          child: const Icon(
                            Icons.edit_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Edit Financial Record',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.secondary,
                                ),
                              ),
                              SizedBox(height: 1),
                              Text(
                                'Update record details, category or amount.',
                                style: TextStyle(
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
                          onPressed: isSaving
                              ? null
                              : () => Navigator.pop(ctx, false),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.cardBorder),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Category',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          DropdownButtonFormField<String>(
                            initialValue: selectedType,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            items: supportedTypes
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(
                                      _formatTypeLabel(t),
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: isSaving
                                ? null
                                : (val) {
                                    if (val != null) {
                                      setDialogState(() => selectedType = val);
                                    }
                                  },
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Description *',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            controller: descCtrl,
                            enabled: !isSaving,
                            onChanged: (_) {
                              if (descError != null) {
                                setDialogState(() => descError = null);
                              }
                            },
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Enter record description',
                              errorText: descError,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Amount *',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            controller: amountCtrl,
                            enabled: !isSaving,
                            inputFormatters: _decimalFormatters,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) {
                              if (amountError != null) {
                                setDialogState(() => amountError = null);
                              }
                            },
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              prefixText: '${AppStrings.currency} ',
                              errorText: amountError,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 11,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Notes (Optional)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            controller: notesCtrl,
                            enabled: !isSaving,
                            maxLines: 2,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Receipt reference, vendor, or remarks',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.cardBorder),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: isSaving
                              ? null
                              : () => Navigator.pop(ctx, false),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            side: const BorderSide(color: AppColors.cardBorder),
                            minimumSize: const Size(0, 36),
                          ),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: isSaving ? null : handleUpdate,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            minimumSize: const Size(0, 36),
                          ),
                          child: Text(isSaving ? 'Saving...' : 'Save Changes'),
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

    descCtrl.dispose();
    amountCtrl.dispose();
    notesCtrl.dispose();

    if (updated == true && mounted) {
      await _loadInvestments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Financial record updated.'),
          backgroundColor: AppColors.success,
        ),
      );
    }
  }

  Future<void> _deleteInvestment(Investment investment) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          title: const Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: AppColors.danger,
                size: 20,
              ),
              SizedBox(width: 8),
              Text('Delete Financial Record?', style: AppTheme.cardTitleStyle),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              'Are you sure you want to delete "${investment.description}" (${DashboardFormatters.currency(investment.amount)})?',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white,
              ),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm == true && investment.id != null) {
      await _investmentRepo.deleteInvestment(investment.id!);
      await _loadInvestments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Financial record deleted.'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 1. Page Header
  // ---------------------------------------------------------------------------

  Widget _buildPageHeader(BuildContext context) {
    final bool isWide = MediaQuery.of(context).size.width >= 900;

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 14),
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
                final shell = AppShellScope.readOf(context);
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
                  'Investments & Expenses',
                  style: TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    letterSpacing: -0.25,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'Track owner investments and operating expenses.',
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
            onPressed: _openAddRecord,
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('Add Record'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              minimumSize: const Size(0, 36),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Category Navigation Tabs & Unified Filter Toolbar
  // ---------------------------------------------------------------------------

  Widget _buildCategoryTab({
    required String tabKey,
    required String label,
    required int count,
    required IconData icon,
  }) {
    final bool isSelected = _selectedTab == tabKey;
    return InkWell(
      onTap: () => _selectTab(tabKey),
      hoverColor: AppColors.surfaceHover,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected ? AppColors.primary : Colors.transparent,
              width: 2.2,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15.5,
              color: isSelected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected
                    ? AppColors.primaryDark
                    : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 1.5),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primaryLight
                    : AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: isSelected
                      ? AppColors.primaryDark
                      : AppColors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateSegmentItem(String key, String label) {
    final bool active = _selectedDateFilter == key;
    return InkWell(
      onTap: () => _selectDateFilter(key),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildCustomDateButton() {
    final bool active =
        _selectedDateFilter == 'custom' && _customDateRange != null;
    return InkWell(
      onTap: _pickCustomDateRange,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryLight : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          border: Border.all(
            color: active ? AppColors.primary : AppColors.cardBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_outlined,
              size: 13.5,
              color: active ? AppColors.primaryDark : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              _customRangeLabel(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppColors.primaryDark : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterToolbar(int totalVisibleCount) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.cardBorder)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final searchField = SizedBox(
            height: 36,
            child: TextField(
              controller: _searchController,
              textAlignVertical: TextAlignVertical.center,
              onChanged: (val) {
                setState(() {
                  _searchQuery = val;
                  _recomputeFiltered();
                });
              },
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12.5,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search by description or notes...',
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
                        icon: const Icon(Icons.close_rounded, size: 15),
                        tooltip: 'Clear search',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                            _recomputeFiltered();
                          });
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
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  borderSide: const BorderSide(color: AppColors.cardBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.4,
                  ),
                ),
              ),
            ),
          );

          final dateSegment = Container(
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDateSegmentItem('today', 'Today'),
                _buildDateSegmentItem('week', '7 Days'),
                _buildDateSegmentItem('month', 'This Month'),
                _buildDateSegmentItem('all', 'All Time'),
              ],
            ),
          );

          final customDateBtn = _buildCustomDateButton();

          final resetBtn = InkWell(
            onTap: _resetFilters,
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.primaryLight.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.3),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.refresh_rounded,
                    size: 13.5,
                    color: AppColors.primaryDark,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Reset',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ],
              ),
            ),
          );

          final countLabel = Text(
            'Showing ${_filteredInvestments.length} of $totalVisibleCount',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: AppColors.textMuted,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          );

          if (constraints.maxWidth >= 860) {
            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 8),
                dateSegment,
                const SizedBox(width: 8),
                customDateBtn,
                if (_hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  resetBtn,
                ],
                const SizedBox(width: 12),
                countLabel,
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searchField,
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          dateSegment,
                          const SizedBox(width: 8),
                          customDateBtn,
                          if (_hasActiveFilters) ...[
                            const SizedBox(width: 8),
                            resetBtn,
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  countLabel,
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Empty States
  // ---------------------------------------------------------------------------

  Widget _buildEmptyState() {
    if (_investments.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 23,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'No Financial Records Yet',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Add your first investment or expense to keep track of your finances.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: const Icon(
                  Icons.search_off_rounded,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'No Matching Records Found',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Try adjusting your search, date range, or selected category.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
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
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Desktop Records Table
  // ---------------------------------------------------------------------------

  Widget _buildTypeBadge(String type, ({Color fg, Color bg}) badge) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
      decoration: BoxDecoration(
        color: badge.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: badge.fg,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              _formatTypeLabel(type),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: badge.fg,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordsTable() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double tableWidth = constraints.maxWidth < 780
            ? 780.0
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
                    color: AppColors.background,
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
                        flex: 14,
                        child: Text('DATE', style: AppTheme.tableHeaderStyle),
                      ),
                      Expanded(
                        flex: 28,
                        child: Text(
                          'DESCRIPTION',
                          style: AppTheme.tableHeaderStyle,
                        ),
                      ),
                      Expanded(
                        flex: 18,
                        child: Text(
                          'CATEGORY',
                          style: AppTheme.tableHeaderStyle,
                        ),
                      ),
                      Expanded(
                        flex: 22,
                        child: Text('NOTES', style: AppTheme.tableHeaderStyle),
                      ),
                      Expanded(
                        flex: 14,
                        child: Text(
                          'AMOUNT',
                          textAlign: TextAlign.right,
                          style: AppTheme.tableHeaderStyle,
                        ),
                      ),
                      SizedBox(
                        width: 108,
                        child: Text(
                          'ACTIONS',
                          textAlign: TextAlign.right,
                          style: AppTheme.tableHeaderStyle,
                        ),
                      ),
                    ],
                  ),
                ),

                // Rows
                Expanded(
                  child: ListView.separated(
                    itemCount: _filteredInvestments.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppColors.cardBorder),
                    itemBuilder: (context, idx) =>
                        _buildRecordRow(_filteredInvestments[idx]),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRecordRow(Investment investment) {
    final badge = _typeColors(investment.type);
    final hasNotes =
        investment.notes != null && investment.notes!.trim().isNotEmpty;

    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: () => _showInvestmentDetailDialog(investment),
        hoverColor: AppColors.surfaceHover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              // Date
              Expanded(
                flex: 14,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    _dateFmt.format(investment.date),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Description
              Expanded(
                flex: 28,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    investment.description,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Category Badge
              Expanded(
                flex: 18,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _buildTypeBadge(investment.type, badge),
                  ),
                ),
              ),

              // Notes
              Expanded(
                flex: 22,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    hasNotes ? investment.notes!.trim() : '—',
                    style: TextStyle(
                      fontSize: 12,
                      color: hasNotes
                          ? AppColors.textSecondary
                          : AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Amount
              Expanded(
                flex: 14,
                child: Text(
                  DashboardFormatters.currency(investment.amount),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Actions (View, Edit, Delete)
              SizedBox(
                width: 108,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.visibility_outlined,
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'View Details',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _showInvestmentDetailDialog(investment),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 17,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'Edit Record',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _openEditInvestmentDialog(investment),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 17,
                        color: AppColors.danger,
                      ),
                      tooltip: 'Delete Record',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _deleteInvestment(investment),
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

  // ---------------------------------------------------------------------------
  // Main Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final dateScopedRecords = _getDateScopedRecords();
    final ownerEntries = dateScopedRecords
        .where((i) => i.type == 'other')
        .toList();
    final expenseEntries = dateScopedRecords
        .where((i) => i.type == 'expense')
        .toList();

    final ownerTotal = ownerEntries.fold<double>(
      0.0,
      (sum, i) => sum + i.amount,
    );
    final expenseTotal = expenseEntries.fold<double>(
      0.0,
      (sum, i) => sum + i.amount,
    );

    final bool isAllTime = _selectedDateFilter == 'all';

    return ResponsiveScaffold(
      title: 'Investments & Expenses',
      currentRoute: '/investments',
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
                  // 2. Three Consistent Equal-Height Summary KPI Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _FinanceSummaryCard(
                          label: 'Owner Investment',
                          value: DashboardFormatters.currency(ownerTotal),
                          subtitle: isAllTime
                              ? 'Total capital contributed'
                              : 'Capital in selected period',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.account_balance_wallet_outlined,
                          onTap: () => _selectTab('other'),
                        ),
                        _FinanceSummaryCard(
                          label: 'Operating Expenses',
                          value: DashboardFormatters.currency(expenseTotal),
                          subtitle: isAllTime
                              ? 'Total business expenses'
                              : 'Expenses in selected period',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.warning,
                          iconBg: AppColors.warningLight,
                          icon: Icons.receipt_long_outlined,
                          onTap: () => _selectTab('expense'),
                        ),
                        _FinanceSummaryCard(
                          label: 'Total Records',
                          value: '${dateScopedRecords.length}',
                          subtitle: dateScopedRecords.isEmpty
                              ? 'Recorded financial entries'
                              : '${ownerEntries.length} investment${ownerEntries.length == 1 ? '' : 's'} • ${expenseEntries.length} expense${expenseEntries.length == 1 ? '' : 's'}',
                          valueColor: AppColors.secondary,
                          iconColor: AppColors.secondary,
                          iconBg: AppColors.surfaceSubtle,
                          icon: Icons.folder_copy_outlined,
                          onTap: () => _selectTab('all'),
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

                  const SizedBox(height: 14),

                  // 3 & 4. Unified Records Card: Horizontal Category Tabs +
                  // Search/Date Toolbar + Records Table / Empty State
                  Expanded(
                    child: Container(
                      decoration: AppTheme.cardDecoration(),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          // Compact Horizontal Category Tabs
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: const BoxDecoration(
                              color: AppColors.surface,
                              border: Border(
                                bottom: BorderSide(color: AppColors.cardBorder),
                              ),
                            ),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _buildCategoryTab(
                                    tabKey: 'all',
                                    label: 'All Records',
                                    count: dateScopedRecords.length,
                                    icon: Icons.view_list_rounded,
                                  ),
                                  const SizedBox(width: 4),
                                  _buildCategoryTab(
                                    tabKey: 'other',
                                    label: 'Owner Investment',
                                    count: ownerEntries.length,
                                    icon: Icons.account_balance_wallet_outlined,
                                  ),
                                  const SizedBox(width: 4),
                                  _buildCategoryTab(
                                    tabKey: 'expense',
                                    label: 'Operating Expenses',
                                    count: expenseEntries.length,
                                    icon: Icons.receipt_long_outlined,
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Search & Date Filter Bar
                          _buildFilterToolbar(dateScopedRecords.length),

                          // Records Table or Empty State
                          Expanded(
                            child: _filteredInvestments.isEmpty
                                ? _buildEmptyState()
                                : _buildRecordsTable(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Consistent KPI summary card with neutral resting border and subtle
/// hover/focus highlight.
class _FinanceSummaryCard extends StatefulWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color valueColor;
  final Color iconColor;
  final Color iconBg;
  final IconData icon;
  final VoidCallback? onTap;

  const _FinanceSummaryCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.valueColor,
    required this.iconColor,
    required this.iconBg,
    required this.icon,
    this.onTap,
  });

  @override
  State<_FinanceSummaryCard> createState() => _FinanceSummaryCardState();
}

class _FinanceSummaryCardState extends State<_FinanceSummaryCard> {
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
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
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
