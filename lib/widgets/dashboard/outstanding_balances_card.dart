import 'package:flutter/material.dart';
import '../../models/customer_model.dart';
import '../../models/dashboard_models.dart';
import '../../models/supplier_model.dart';
import '../../utils/constants.dart';

enum _BalanceTab { receivables, payables }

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
  _BalanceTab _tab = _BalanceTab.receivables;

  @override
  Widget build(BuildContext context) {
    final double netPosition = widget.totalReceivables - widget.totalPayables;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.025),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Outstanding Balances',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Current receivables & supplier payables',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: netPosition >= 0
                      ? AppColors.primaryLight
                      : AppColors.warningLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Net: ${DashboardFormatters.currency(netPosition)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: netPosition >= 0
                        ? AppColors.primaryDark
                        : AppColors.warning,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Summary Dual Tiles (Receivable vs Payable)
          Row(
            children: [
              Expanded(
                child: _BalanceSummaryTile(
                  label: 'Customer Udhaar',
                  sublabel:
                      '${widget.receivableCustomers.length} account(s) receivable',
                  amount: DashboardFormatters.currency(
                    widget.totalReceivables,
                    showDecimals: false,
                  ),
                  icon: Icons.call_received_rounded,
                  accentColor: AppColors.danger,
                  bgColor: AppColors.dangerLight,
                  selected: _tab == _BalanceTab.receivables,
                  onTap: () =>
                      setState(() => _tab = _BalanceTab.receivables),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BalanceSummaryTile(
                  label: 'Supplier Payables',
                  sublabel:
                      '${widget.payableSuppliers.length} vendor(s) payable',
                  amount: DashboardFormatters.currency(
                    widget.totalPayables,
                    showDecimals: false,
                  ),
                  icon: Icons.call_made_rounded,
                  accentColor: AppColors.warning,
                  bgColor: AppColors.warningLight,
                  selected: _tab == _BalanceTab.payables,
                  onTap: () => setState(() => _tab = _BalanceTab.payables),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),

          // Top Accounts List
          if (_tab == _BalanceTab.receivables)
            _buildReceivablesList()
          else
            _buildPayablesList(),

          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.cardBorder),
          const SizedBox(height: 8),

          // Footer Action
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _tab == _BalanceTab.receivables
                  ? widget.onOpenCustomers
                  : widget.onOpenPurchases,
              icon: Icon(
                _tab == _BalanceTab.receivables
                    ? Icons.people_outline_rounded
                    : Icons.business_outlined,
                size: 15,
              ),
              label: Text(
                _tab == _BalanceTab.receivables
                    ? 'Manage Customer Udhaar'
                    : 'Manage Supplier Payables',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReceivablesList() {
    final items = widget.receivableCustomers.take(5).toList();
    if (items.isEmpty) {
      return _buildEmptyTab(
        'No pending customer Udhaar balances',
        'All customer accounts are settled.',
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, color: AppColors.cardBorder),
      itemBuilder: (context, idx) {
        final c = items[idx];
        return _AccountRow(
          initials: _initials(c.name),
          title: c.name,
          subtitle: c.phone?.isNotEmpty == true
              ? c.phone!
              : 'Total spent: ${DashboardFormatters.currency(c.totalSpent)}',
          amount: DashboardFormatters.currency(c.outstandingBalance),
          amountColor: AppColors.danger,
          avatarBg: AppColors.dangerLight,
          avatarFg: AppColors.danger,
          onTap: widget.onOpenCustomers,
        );
      },
    );
  }

  Widget _buildPayablesList() {
    final items = widget.payableSuppliers.take(5).toList();
    if (items.isEmpty) {
      return _buildEmptyTab(
        'No pending supplier payables',
        'All supplier balances are settled.',
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, color: AppColors.cardBorder),
      itemBuilder: (context, idx) {
        final s = items[idx];
        final subtitle = (s.company != null && s.company!.trim().isNotEmpty)
            ? s.company!.trim()
            : (s.phone?.isNotEmpty == true ? s.phone! : 'Supplier account');

        return _AccountRow(
          initials: _initials(s.name),
          title: s.name,
          subtitle: subtitle,
          amount: DashboardFormatters.currency(s.balance),
          amountColor: AppColors.warning,
          avatarBg: AppColors.warningLight,
          avatarFg: AppColors.warning,
          onTap: widget.onOpenPurchases,
        );
      },
    );
  }

  Widget _buildEmptyTab(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      child: Center(
        child: Column(
          children: [
            const Icon(
              Icons.check_circle_outline_rounded,
              color: AppColors.success,
              size: 26,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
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
  final bool selected;
  final VoidCallback onTap;

  const _BalanceSummaryTile({
    required this.label,
    required this.sublabel,
    required this.amount,
    required this.icon,
    required this.accentColor,
    required this.bgColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? bgColor.withValues(alpha: 0.7) : AppColors.background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.55)
                  : AppColors.cardBorder,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Icon(icon, size: 14, color: accentColor),
                  ),
                  const SizedBox(width: 7),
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
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                sublabel,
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
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  final String initials;
  final String title;
  final String subtitle;
  final String amount;
  final Color amountColor;
  final Color avatarBg;
  final Color avatarFg;
  final VoidCallback onTap;

  const _AccountRow({
    required this.initials,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.amountColor,
    required this.avatarBg,
    required this.avatarFg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      hoverColor: AppColors.surfaceHover,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: avatarBg,
                borderRadius: BorderRadius.circular(8),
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
            const SizedBox(width: 8),
            Text(
              amount,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: amountColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

