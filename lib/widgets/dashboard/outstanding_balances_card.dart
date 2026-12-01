import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../models/customer_model.dart';
import '../../models/dashboard_models.dart';
import '../../models/supplier_model.dart';
import '../../utils/constants.dart';

enum _BalanceTab { receivables, payables }

enum _BalanceDestination { customers, suppliers }

class OutstandingBalancesCard extends StatefulWidget {
  final double totalReceivables;
  final double totalPayables;
  final List<Customer> receivableCustomers;
  final List<Supplier> payableSuppliers;
  final VoidCallback onOpenCustomers;
  final VoidCallback onOpenPurchases;

  const OutstandingBalancesCard({
    super.key,
    required this.totalReceivables,
    required this.totalPayables,
    required this.receivableCustomers,
    required this.payableSuppliers,
    required this.onOpenCustomers,
    required this.onOpenPurchases,
  });

  @override
  State<OutstandingBalancesCard> createState() =>
      _OutstandingBalancesCardState();
}

class _OutstandingBalancesCardState extends State<OutstandingBalancesCard> {
  static final NumberFormat _wholeNumber = NumberFormat('#,##0');

  _BalanceTab _tab = _BalanceTab.receivables;
  bool _userSelectedTab = false;

  bool get _hasReceivables =>
      widget.totalReceivables > 0 || widget.receivableCustomers.isNotEmpty;

  bool get _hasPayables =>
      widget.totalPayables > 0 || widget.payableSuppliers.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _syncDefaultTab();
  }

  @override
  void didUpdateWidget(covariant OutstandingBalancesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_userSelectedTab) {
      _syncDefaultTab();
    }
  }

  void _syncDefaultTab() {
    if (!_hasReceivables && _hasPayables) {
      _tab = _BalanceTab.payables;
    } else {
      _tab = _BalanceTab.receivables;
    }
  }

  String _formatNetAmount(double amount) {
    final symbol = AppStrings.currency == 'Rs' ? 'Rs.' : AppStrings.currency;
    final prefix = amount < 0 ? '-$symbol ' : '$symbol ';
    return '$prefix${_wholeNumber.format(amount.abs())}';
  }

  @override
  Widget build(BuildContext context) {
    final double netPosition = widget.totalReceivables - widget.totalPayables;
    final bool allSettled = !_hasReceivables && !_hasPayables;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header with Net Position Badge
          LayoutBuilder(
            builder: (context, constraints) {
              const titleBlock = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Outstanding Balances',
                    style: AppTheme.cardTitleStyle,
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Track customer dues and supplier payments.',
                    style: AppTheme.cardSubtitleStyle,
                  ),
                ],
              );

              final netBadge = Tooltip(
                message:
                    'Net Position = Customer Receivables minus Supplier Payables',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: netPosition < 0
                        ? AppColors.warningLight
                        : AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                      color: netPosition < 0
                          ? AppColors.warning.withValues(alpha: 0.35)
                          : AppColors.accentSoft,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Net Position: ${_formatNetAmount(netPosition)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: netPosition < 0
                              ? AppColors.warning
                              : AppColors.primaryDark,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        Icons.info_outline_rounded,
                        size: 13,
                        color: netPosition < 0
                            ? AppColors.warning
                            : AppColors.primaryDark,
                      ),
                    ],
                  ),
                ),
              );

              if (constraints.maxWidth >= 560) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Expanded(child: titleBlock),
                    const SizedBox(width: 12),
                    netBadge,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleBlock,
                  const SizedBox(height: 8),
                  netBadge,
                ],
              );
            },
          ),

          const SizedBox(height: 14),

          // 2 & 3. Equal-Size Summary Cards: Customer Receivables & Supplier Payables
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _BalanceSummaryTile(
                    label: 'Customer Receivables',
                    sublabel:
                        '${widget.receivableCustomers.length} customer${widget.receivableCustomers.length == 1 ? '' : 's'} with outstanding balance${widget.receivableCustomers.length == 1 ? '' : 's'}',
                    amount: DashboardFormatters.currency(
                      widget.totalReceivables,
                      showDecimals: false,
                    ),
                    icon: Icons.call_received_rounded,
                    accentColor: AppColors.danger,
                    bgColor: AppColors.dangerLight,
                    hasBalance: _hasReceivables,
                    selected: !allSettled && _tab == _BalanceTab.receivables,
                    onTap: () => setState(() {
                      _userSelectedTab = true;
                      _tab = _BalanceTab.receivables;
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _BalanceSummaryTile(
                    label: 'Supplier Payables',
                    sublabel:
                        '${widget.payableSuppliers.length} supplier${widget.payableSuppliers.length == 1 ? '' : 's'} with outstanding payment${widget.payableSuppliers.length == 1 ? '' : 's'}',
                    amount: DashboardFormatters.currency(
                      widget.totalPayables,
                      showDecimals: false,
                    ),
                    icon: Icons.call_made_rounded,
                    accentColor: AppColors.warning,
                    bgColor: AppColors.warningLight,
                    hasBalance: _hasPayables,
                    selected: !allSettled && _tab == _BalanceTab.payables,
                    onTap: () => setState(() {
                      _userSelectedTab = true;
                      _tab = _BalanceTab.payables;
                    }),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 10),

          // 4. Unified Settled Empty State or Active Tab Account List
          if (allSettled)
            _buildEmptyState(
              title: 'All Accounts Settled',
              description:
                  'There are no outstanding customer or supplier balances.',
            )
          else if (_tab == _BalanceTab.receivables)
            _buildReceivablesList()
          else
            _buildPayablesList(),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),

          // 5. Footer: Payment Shortcuts + View All Balances
          LayoutBuilder(
            builder: (context, constraints) {
              final shortcuts = Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.onOpenCustomers,
                    icon: const Icon(
                      Icons.payments_outlined,
                      size: 14,
                      color: AppColors.secondary,
                    ),
                    label: const Text('Record Customer Payment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.cardBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: widget.onOpenPurchases,
                    icon: const Icon(
                      Icons.account_balance_outlined,
                      size: 14,
                      color: AppColors.secondary,
                    ),
                    label: const Text('Record Supplier Payment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.textPrimary,
                      side: const BorderSide(color: AppColors.cardBorder),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              );

              final viewAllAction = PopupMenuButton<_BalanceDestination>(
                tooltip: 'Open customer or supplier balances',
                offset: const Offset(0, -104),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                  side: const BorderSide(color: AppColors.cardBorder),
                ),
                onSelected: (dest) {
                  if (dest == _BalanceDestination.customers) {
                    widget.onOpenCustomers();
                  } else {
                    widget.onOpenPurchases();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _BalanceDestination.customers,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.people_outline_rounded,
                          size: 16,
                          color: AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Customer Receivables (${DashboardFormatters.currency(widget.totalReceivables)})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: _BalanceDestination.suppliers,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.business_outlined,
                          size: 16,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Supplier Payables (${DashboardFormatters.currency(widget.totalPayables)})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Text(
                        'View All Balances',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: AppColors.primaryDark,
                      ),
                    ],
                  ),
                ),
              );

              if (constraints.maxWidth >= 620) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(child: shortcuts),
                    const SizedBox(width: 12),
                    viewAllAction,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  shortcuts,
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: viewAllAction,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildReceivablesList() {
    final items = widget.receivableCustomers.take(5).toList();
    if (items.isEmpty) {
      return _buildEmptyState(
        title: 'No Customer Dues Outstanding',
        description:
            'All customer accounts are settled. Supplier payables still have ${DashboardFormatters.currency(widget.totalPayables)} due.',
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int idx = 0; idx < items.length; idx++) ...[
          _AccountRow(
            initials: _initials(items[idx].name),
            title: items[idx].name,
            subtitle: items[idx].phone?.isNotEmpty == true
                ? items[idx].phone!
                : 'Total spent: ${DashboardFormatters.currency(items[idx].totalSpent)}',
            statusLabel: 'Due',
            statusBg: AppColors.dangerLight,
            statusFg: AppColors.danger,
            amount: DashboardFormatters.currency(items[idx].outstandingBalance),
            amountColor: AppColors.danger,
            avatarBg: AppColors.dangerLight,
            avatarFg: AppColors.danger,
            actionTooltip: 'Open customer balance',
            onTap: widget.onOpenCustomers,
          ),
          if (idx < items.length - 1)
            const Divider(height: 1, color: AppColors.cardBorder),
        ],
      ],
    );
  }

  Widget _buildPayablesList() {
    final items = widget.payableSuppliers.take(5).toList();
    if (items.isEmpty) {
      return _buildEmptyState(
        title: 'No Supplier Payables Due',
        description:
            'All supplier accounts are settled. Customer receivables still have ${DashboardFormatters.currency(widget.totalReceivables)} outstanding.',
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int idx = 0; idx < items.length; idx++) ...[
          _AccountRow(
            initials: _initials(items[idx].name),
            title: items[idx].name,
            subtitle: (items[idx].company != null &&
                    items[idx].company!.trim().isNotEmpty)
                ? items[idx].company!.trim()
                : (items[idx].phone?.isNotEmpty == true
                    ? items[idx].phone!
                    : 'Supplier account'),
            statusLabel: 'Payable',
            statusBg: AppColors.warningLight,
            statusFg: AppColors.warning,
            amount: DashboardFormatters.currency(items[idx].balance),
            amountColor: AppColors.warning,
            avatarBg: AppColors.warningLight,
            avatarFg: AppColors.warning,
            actionTooltip: 'Open supplier payable',
            onTap: widget.onOpenPurchases,
          ),
          if (idx < items.length - 1)
            const Divider(height: 1, color: AppColors.cardBorder),
        ],
      ],
    );
  }

  Widget _buildEmptyState({
    required String title,
    required String description,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      decoration: AppTheme.subtlePanelDecoration(),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            color: AppColors.success,
            size: 20,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
}

class _BalanceSummaryTile extends StatelessWidget {
  final String label;
  final String sublabel;
  final String amount;
  final IconData icon;
  final Color accentColor;
  final Color bgColor;
  final bool hasBalance;
  final bool selected;
  final VoidCallback onTap;

  const _BalanceSummaryTile({
    required this.label,
    required this.sublabel,
    required this.amount,
    required this.icon,
    required this.accentColor,
    required this.bgColor,
    required this.hasBalance,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color effectiveAmountColor =
        hasBalance ? accentColor : AppColors.textPrimary;
    final Color effectiveIconBg =
        hasBalance ? bgColor : AppColors.surfaceSubtle;
    final Color effectiveIconFg =
        hasBalance ? accentColor : AppColors.textSecondary;

    return Material(
      color: selected ? bgColor.withValues(alpha: 0.6) : AppColors.background,
      borderRadius: BorderRadius.circular(AppTheme.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.5)
                  : AppColors.cardBorder,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: effectiveIconBg,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Icon(icon, size: 14, color: effectiveIconFg),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                amount,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: effectiveAmountColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                sublabel,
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
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  final String initials;
  final String title;
  final String subtitle;
  final String statusLabel;
  final Color statusBg;
  final Color statusFg;
  final String amount;
  final Color amountColor;
  final Color avatarBg;
  final Color avatarFg;
  final String actionTooltip;
  final VoidCallback onTap;

  const _AccountRow({
    required this.initials,
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.statusBg,
    required this.statusFg,
    required this.amount,
    required this.amountColor,
    required this.avatarBg,
    required this.avatarFg,
    required this.actionTooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      hoverColor: AppColors.surfaceHover,
      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: avatarBg,
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: Center(
                child: Text(
                  initials,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: avatarFg,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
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
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: statusBg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: statusFg,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              amount,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: amountColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Tooltip(
              message: actionTooltip,
              child: const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
