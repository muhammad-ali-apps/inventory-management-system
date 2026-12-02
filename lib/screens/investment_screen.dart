import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../database/investment_repository.dart';
import '../models/dashboard_models.dart';
import '../models/investment_model.dart';
import '../utils/constants.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard/common/erp_empty_state.dart';
import '../widgets/responsive_scaffold.dart';

class InvestmentsScreen extends StatefulWidget {
  const InvestmentsScreen({super.key});

  @override
  _InvestmentsScreenState createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen>
    with AppShellTabRefreshMixin<InvestmentsScreen> {
  @override
  String get shellTabRoute => '/investments';

  @override
  void onShellTabRefreshed() => _loadInvestments(showFullLoader: false);
  static final DateFormat _dateFmt = DateFormat('dd MMM yyyy');
  static final List<TextInputFormatter> _decimalFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
  ];

  final InvestmentRepository _investmentRepo = InvestmentRepository();

  List<Investment> _investments = [];
  List<Investment> _filteredInvestments = [];
  bool _isLoading = true;
  String _selectedFilter = 'all'; // all, other, product_purchase, expense
  double _totalAmount = 0;

  @override
  void initState() {
    super.initState();
    _loadInvestments(showFullLoader: true);
  }

  Future<void> _loadInvestments({bool showFullLoader = false}) async {
    if (showFullLoader) {
      setState(() => _isLoading = true);
    }

    try {
      final investments = await _investmentRepo.getAllInvestments();
      if (!mounted) return;

      double total = 0;
      for (final inv in investments) {
        total += inv.amount;
      }

      setState(() {
        _investments = investments;
        _totalAmount = total;
        _isLoading = false;
      });
      _filterInvestments(_selectedFilter);
    } catch (e) {
      debugPrint('Error loading investments: $e');
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _filterInvestments(String type) {
    setState(() {
      _selectedFilter = type;
      if (type == 'all') {
        _filteredInvestments = List<Investment>.from(_investments);
      } else {
        _filteredInvestments = _investments
            .where((inv) => inv.type == type)
            .toList();
      }
    });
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
      case 'product_purchase':
        return 'Stock Purchase';
      case 'expense':
        return 'Operating Expense';
      default:
        return type;
    }
  }

  ({Color fg, Color bg}) _typeColors(String type) {
    switch (type) {
      case 'other':
        return (fg: AppColors.primary, bg: AppColors.primaryLight);
      case 'product_purchase':
        return (fg: AppColors.info, bg: AppColors.infoLight);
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
    final categoryLabel =
        (investment.productName != null &&
            investment.productName!.trim().isNotEmpty)
        ? investment.productName!.trim()
        : '—';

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
          constraints: const BoxConstraints(maxWidth: 480),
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badge.bg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _formatTypeLabel(investment.type),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: badge.fg,
                        ),
                      ),
                    ),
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
                    _detailRow('Type', _formatTypeLabel(investment.type)),
                    const SizedBox(height: 10),
                    _detailRow('Category / Linked Item', categoryLabel),
                    const SizedBox(height: 10),
                    _detailRow('Payment Method', '—'),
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
                          height: 1.4,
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
          width: 145,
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

    const supportedTypes = ['other', 'product_purchase', 'expense'];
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
                productId: selectedType == 'product_purchase'
                    ? investment.productId
                    : null,
                productName: selectedType == 'product_purchase'
                    ? investment.productName
                    : null,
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
                                'Update record details, type or amount.',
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
                            'Record Type',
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
  // Page Header, Summary Cards, Filter Bar & Desktop Table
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
              onPressed: () => Scaffold.maybeOf(context)?.openDrawer(),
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
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 1),
                Text(
                  'Track owner capital, stock purchases and operating expenses.',
                  style: TextStyle(
                    fontSize: 11.5,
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard({
    required String label,
    required String value,
    required String subtitle,
    required Color iconColor,
    required Color iconBg,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: AppTheme.cardDecoration().copyWith(
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.cardBorder,
              width: isSelected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                ),
                child: Icon(icon, color: iconColor, size: 18),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.secondary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 10.5,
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
        ),
      ),
    );
  }

  Widget _buildFilterTab(String label, String filterKey, int count) {
    final isSelected = _selectedFilter == filterKey;
    return InkWell(
      onTap: () => _filterInvestments(filterKey),
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSelected ? AppColors.secondary : AppColors.background,
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: isSelected ? AppColors.secondary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          '$label ($count)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSecondary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    if (_investments.isEmpty) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ErpEmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'No financial records yet',
            description:
                "Record owner investments, stock purchases and operating expenses to track your shop's finances.",
            actionLabel: 'Add Financial Record',
            onAction: _openAddRecord,
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: ErpEmptyState(
          icon: Icons.filter_list_off_rounded,
          title: 'No matching financial records',
          description:
              'No ${_formatTypeLabel(_selectedFilter).toLowerCase()} records found. Switch to All Records to view all entries.',
          actionLabel: 'Show All Records',
          onAction: () => _filterInvestments('all'),
        ),
      ),
    );
  }

  Widget _buildRecordsTable() {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidth = constraints.maxWidth < 940
              ? 940.0
              : constraints.maxWidth;

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              height: constraints.maxHeight,
              child: Column(
                children: [
                  // Header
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
                          flex: 12,
                          child: Text('DATE', style: AppTheme.tableHeaderStyle),
                        ),
                        Expanded(
                          flex: 25,
                          child: Text(
                            'DESCRIPTION',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text('TYPE', style: AppTheme.tableHeaderStyle),
                        ),
                        Expanded(
                          flex: 15,
                          child: Text(
                            'CATEGORY',
                            style: AppTheme.tableHeaderStyle,
                          ),
                        ),
                        Expanded(
                          flex: 13,
                          child: Text(
                            'PAYMENT METHOD',
                            style: AppTheme.tableHeaderStyle,
                          ),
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
                          width: 112,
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
      ),
    );
  }

  Widget _buildRecordRow(Investment investment) {
    final badge = _typeColors(investment.type);
    final hasNotes =
        investment.notes != null && investment.notes!.trim().isNotEmpty;
    final hasProduct =
        investment.productName != null &&
        investment.productName!.trim().isNotEmpty;

    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: () => _showInvestmentDetailDialog(investment),
        hoverColor: AppColors.surfaceSubtle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              // Date
              Expanded(
                flex: 12,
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

              // Description
              Expanded(
                flex: 25,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        investment.description,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (hasNotes) ...[
                        const SizedBox(height: 1),
                        Text(
                          investment.notes!.trim(),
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
              ),

              // Type
              Expanded(
                flex: 16,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badge.bg,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _formatTypeLabel(investment.type),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badge.fg,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),

              // Category (linked product when available, otherwise honest dash)
              Expanded(
                flex: 15,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    hasProduct ? investment.productName!.trim() : '—',
                    style: TextStyle(
                      fontSize: 12,
                      color: hasProduct
                          ? AppColors.textSecondary
                          : AppColors.textMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),

              // Payment Method (not stored on investments schema)
              const Expanded(
                flex: 13,
                child: Text(
                  '—',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                    color: AppColors.textPrimary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),

              // Actions (View, Edit, Delete)
              SizedBox(
                width: 112,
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
                      onPressed: () => _showInvestmentDetailDialog(investment),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        size: 18,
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
                        size: 18,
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

  @override
  Widget build(BuildContext context) {
    final ownerEntries = _investments.where((i) => i.type == 'other').toList();
    final purchaseEntries = _investments
        .where((i) => i.type == 'product_purchase')
        .toList();
    final expenseEntries = _investments
        .where((i) => i.type == 'expense')
        .toList();

    final ownerTotal = ownerEntries.fold<double>(
      0.0,
      (sum, i) => sum + i.amount,
    );
    final productTotal = purchaseEntries.fold<double>(
      0.0,
      (sum, i) => sum + i.amount,
    );
    final expenseTotal = expenseEntries.fold<double>(
      0.0,
      (sum, i) => sum + i.amount,
    );

    final visibleTotal = _selectedFilter == 'all'
        ? _totalAmount
        : _filteredInvestments.fold<double>(0.0, (sum, i) => sum + i.amount);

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
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // 2. Three Compact Summary Cards
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cards = [
                        _buildSummaryCard(
                          label: 'Owner Investment',
                          value: DashboardFormatters.currency(ownerTotal),
                          subtitle:
                              '${ownerEntries.length} capital record${ownerEntries.length == 1 ? '' : 's'}',
                          iconColor: AppColors.primary,
                          iconBg: AppColors.primaryLight,
                          icon: Icons.account_balance_wallet_outlined,
                          isSelected: _selectedFilter == 'other',
                          onTap: () => _filterInvestments(
                            _selectedFilter == 'other' ? 'all' : 'other',
                          ),
                        ),
                        _buildSummaryCard(
                          label: 'Stock Purchases',
                          value: DashboardFormatters.currency(productTotal),
                          subtitle:
                              '${purchaseEntries.length} purchase record${purchaseEntries.length == 1 ? '' : 's'}',
                          iconColor: AppColors.info,
                          iconBg: AppColors.infoLight,
                          icon: Icons.inventory_2_outlined,
                          isSelected: _selectedFilter == 'product_purchase',
                          onTap: () => _filterInvestments(
                            _selectedFilter == 'product_purchase'
                                ? 'all'
                                : 'product_purchase',
                          ),
                        ),
                        _buildSummaryCard(
                          label: 'Operating Expenses',
                          value: DashboardFormatters.currency(expenseTotal),
                          subtitle:
                              '${expenseEntries.length} expense record${expenseEntries.length == 1 ? '' : 's'}',
                          iconColor: AppColors.warning,
                          iconBg: AppColors.warningLight,
                          icon: Icons.receipt_long_outlined,
                          isSelected: _selectedFilter == 'expense',
                          onTap: () => _filterInvestments(
                            _selectedFilter == 'expense' ? 'all' : 'expense',
                          ),
                        ),
                      ];

                      if (constraints.maxWidth >= 660) {
                        return Row(
                          children: [
                            for (int i = 0; i < cards.length; i++) ...[
                              Expanded(child: cards[i]),
                              if (i < cards.length - 1)
                                const SizedBox(width: 12),
                            ],
                          ],
                        );
                      }

                      return Column(
                        children: [
                          cards[0],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: cards[1]),
                              const SizedBox(width: 10),
                              Expanded(child: cards[2]),
                            ],
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 12),

                  // 3. Filter Tabs Toolbar
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: AppTheme.cardDecoration(),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _buildFilterTab(
                              'All Records',
                              'all',
                              _investments.length,
                            ),
                            _buildFilterTab(
                              'Owner Investment',
                              'other',
                              ownerEntries.length,
                            ),
                            _buildFilterTab(
                              'Stock Purchases',
                              'product_purchase',
                              purchaseEntries.length,
                            ),
                            _buildFilterTab(
                              'Operating Expenses',
                              'expense',
                              expenseEntries.length,
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _selectedFilter == 'all'
                                  ? 'Combined Total: ${DashboardFormatters.currency(visibleTotal)}'
                                  : 'Filtered Total: ${DashboardFormatters.currency(visibleTotal)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            if (_selectedFilter != 'all') ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () => _filterInvestments('all'),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(0, 28),
                                ),
                                child: const Text(
                                  'Clear',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 4 & 5. Desktop Records Table or Clean Empty State
                  Expanded(
                    child: _filteredInvestments.isEmpty
                        ? _buildEmptyState()
                        : _buildRecordsTable(),
                  ),
                ],
              ),
            ),
    );
  }
}
