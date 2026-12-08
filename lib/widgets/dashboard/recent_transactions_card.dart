import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../models/dashboard_models.dart';
import '../../models/sale_model.dart';
import '../../utils/accounting_display_utils.dart';
import '../../utils/constants.dart';

enum _TransactionFilter { all, sales, purchases }

class RecentTransactionsCard extends StatefulWidget {
  final List<DashboardTransaction> transactions;
  final ValueChanged<Sale> onPrintInvoice;
  final VoidCallback onViewAllSales;
  final VoidCallback onViewAllPurchases;

  const RecentTransactionsCard({
    super.key,
    required this.transactions,
    required this.onPrintInvoice,
    required this.onViewAllSales,
    required this.onViewAllPurchases,
  });

  @override
  State<RecentTransactionsCard> createState() => _RecentTransactionsCardState();
}

class _RecentTransactionsCardState extends State<RecentTransactionsCard> {
  _TransactionFilter _filter = _TransactionFilter.all;

  List<DashboardTransaction> get _filteredRows {
    switch (_filter) {
      case _TransactionFilter.sales:
        return widget.transactions
            .where((t) => t.type == DashboardTransactionType.sale)
            .take(8)
            .toList();
      case _TransactionFilter.purchases:
        return widget.transactions
            .where((t) => t.type == DashboardTransactionType.purchase)
            .take(8)
            .toList();
      case _TransactionFilter.all:
        return widget.transactions.take(8).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filteredRows;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Recent Transactions',
                    style: AppTheme.cardTitleStyle,
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Latest sales invoices and supplier purchases.',
                    style: AppTheme.cardSubtitleStyle,
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildFilterGroup(),
                  TextButton(
                    onPressed: widget.onViewAllSales,
                    child: const Text('All Sales'),
                  ),
                  TextButton(
                    onPressed: widget.onViewAllPurchases,
                    child: const Text('All Purchases'),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 14),

          if (rows.isEmpty)
            _buildEmptyState()
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final double minTableWidth =
                    constraints.maxWidth > 760 ? constraints.maxWidth : 760;

                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: minTableWidth,
                    child: Column(
                      children: [
                        // Table Header Row
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: AppTheme.subtlePanelDecoration(),
                          child: const Row(
                            children: [
                              Expanded(
                                flex: 22,
                                child: _TableHeaderCell('REFERENCE & TYPE'),
                              ),
                              Expanded(
                                flex: 26,
                                child: _TableHeaderCell('ITEM / DETAILS'),
                              ),
                              Expanded(
                                flex: 18,
                                child: _TableHeaderCell('CUSTOMER / SUPPLIER'),
                              ),
                              Expanded(
                                flex: 15,
                                child: _TableHeaderCell('DATE'),
                              ),
                              Expanded(
                                flex: 16,
                                child: _TableHeaderCell('STATUS'),
                              ),
                              Expanded(
                                flex: 15,
                                child: _TableHeaderCell(
                                  'AMOUNT',
                                  alignRight: true,
                                ),
                              ),
                              SizedBox(
                                width: 52,
                                child: _TableHeaderCell(
                                  'ACTION',
                                  alignRight: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: rows.length,
                          separatorBuilder: (_, __) => const Divider(
                            height: 1,
                            color: AppColors.cardBorder,
                          ),
                          itemBuilder: (context, idx) => _TransactionRow(
                            item: rows[idx],
                            onPrintInvoice: widget.onPrintInvoice,
                            onViewAllPurchases: widget.onViewAllPurchases,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildFilterGroup() {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _filterPill('All', _TransactionFilter.all),
          _filterPill('Sales', _TransactionFilter.sales),
          _filterPill('Purchases', _TransactionFilter.purchases),
        ],
      ),
    );
  }

  Widget _filterPill(String label, _TransactionFilter value) {
    final bool active = _filter == value;
    return InkWell(
      onTap: () => setState(() => _filter = value),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
        decoration: BoxDecoration(
          color: active ? AppColors.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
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

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: AppTheme.subtlePanelDecoration(),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 24,
            color: AppColors.textMuted,
          ),
          SizedBox(height: 8),
          Text(
            'No recent transactions found.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: 3),
          Text(
            'Sales invoices and supplier purchases will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _TableHeaderCell extends StatelessWidget {
  final String text;
  final bool alignRight;

  const _TableHeaderCell(this.text, {this.alignRight = false});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      style: AppTheme.tableHeaderStyle,
    );
  }
}

class _TransactionRow extends StatefulWidget {
  final DashboardTransaction item;
  final ValueChanged<Sale> onPrintInvoice;
  final VoidCallback onViewAllPurchases;

  const _TransactionRow({
    required this.item,
    required this.onPrintInvoice,
    required this.onViewAllPurchases,
  });

  @override
  State<_TransactionRow> createState() => _TransactionRowState();
}

class _TransactionRowState extends State<_TransactionRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final bool isSale = item.type == DashboardTransactionType.sale;
    final statusStyle = _statusStyle(item);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        color: _hovered ? AppColors.surfaceHover : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            // Reference & Type
            Expanded(
              flex: 22,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: isSale
                          ? AppColors.primaryLight
                          : AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: isSale
                            ? AppColors.accentSoft
                            : AppColors.cardBorder,
                      ),
                    ),
                    child: Text(
                      isSale ? 'SALE' : 'PO',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: isSale
                            ? AppColors.primaryDark
                            : AppColors.secondary,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.referenceNo,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

            // Item Summary & Payment Method
            Expanded(
              flex: 26,
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.itemSummary,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      item.paymentMethod,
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
            ),

            // Customer / Supplier
            Expanded(
              flex: 18,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  item.partyName,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),

            // Date
            Expanded(
              flex: 15,
              child: Text(
                DashboardFormatters.dateTime(item.timestamp),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textSecondary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),

            // Status Tag
            Expanded(
              flex: 16,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusStyle.bg,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: statusStyle.fg,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          item.statusLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: statusStyle.fg,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Amount (+ Profit on Sales, or Returned amount on Returned Sales/Purchases)
            Expanded(
              flex: 15,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isSale && item.isAmountIncomplete) ...[
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 13,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 3),
                      ],
                      Text(
                        isSale && item.isAmountIncomplete
                            ? AccountingDisplayUtils.incompleteLabel
                            : DashboardFormatters.currency(item.amount),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: isSale && item.isAmountIncomplete
                              ? AppColors.warning
                              : (item.isReturnedSale ||
                                      item.purchaseReturnState ==
                                          PurchaseReturnState.fullyReturned
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary),
                          decoration: item.isReturnedSale ||
                                  item.purchaseReturnState ==
                                      PurchaseReturnState.fullyReturned
                              ? TextDecoration.lineThrough
                              : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (isSale && !item.isReturnedSale) ...[
                    if (item.isProfitIncomplete)
                      const Text(
                        'Profit: Incomplete',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.warning,
                        ),
                      )
                    else if (item.profit != null)
                      Text(
                        '${item.profit! >= 0 ? '+' : ''}${DashboardFormatters.currency(item.profit!)} profit',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: item.profit! >= 0
                              ? AppColors.success
                              : AppColors.danger,
                        ),
                      ),
                    if (item.isPartiallyReturnedSale && item.returnedAmount > 0)
                      Text(
                        'Ret: ${DashboardFormatters.currency(item.returnedAmount)}',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: AppColors.warning,
                        ),
                      ),
                  ] else if (!isSale &&
                      item.purchaseReturnState ==
                          PurchaseReturnState.partiallyReturned)
                    Text(
                      'Ret: ${DashboardFormatters.currency(item.returnedAmount)}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.warning,
                      ),
                    )
                  else if (!isSale &&
                      item.purchaseReturnState ==
                          PurchaseReturnState.fullyReturned)
                    Text(
                      'Ret: ${DashboardFormatters.currency(item.returnedAmount)}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.danger,
                      ),
                    ),
                ],
              ),
            ),

            // Action
            SizedBox(
              width: 52,
              child: Align(
                alignment: Alignment.centerRight,
                child: isSale && item.sale != null
                    ? IconButton(
                        icon: const Icon(
                          Icons.print_outlined,
                          size: 17,
                          color: AppColors.textSecondary,
                        ),
                        tooltip: 'Preview & Print Invoice',
                        splashRadius: 18,
                        onPressed: () => widget.onPrintInvoice(item.sale!),
                      )
                    : IconButton(
                        icon: const Icon(
                          Icons.open_in_new_rounded,
                          size: 16,
                          color: AppColors.textMuted,
                        ),
                        tooltip: 'Open Purchases',
                        splashRadius: 18,
                        onPressed: widget.onViewAllPurchases,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  _StatusStyle _statusStyle(DashboardTransaction item) {
    if (item.isReturnedSale ||
        item.purchaseReturnState == PurchaseReturnState.fullyReturned) {
      return const _StatusStyle(
        fg: AppColors.danger,
        bg: AppColors.dangerLight,
      );
    }
    if (item.isPartiallyReturnedSale ||
        item.purchaseReturnState == PurchaseReturnState.partiallyReturned ||
        item.statusLabel.toLowerCase() == 'incomplete') {
      return const _StatusStyle(
        fg: AppColors.warning,
        bg: AppColors.warningLight,
      );
    }
    final normalized = item.statusLabel.toLowerCase();
    if (normalized == 'paid') {
      return const _StatusStyle(
        fg: AppColors.success,
        bg: AppColors.successLight,
      );
    }
    if (normalized == 'partial') {
      return const _StatusStyle(
        fg: AppColors.warning,
        bg: AppColors.warningLight,
      );
    }
    return const _StatusStyle(
      fg: AppColors.danger,
      bg: AppColors.dangerLight,
    );
  }
}

class _StatusStyle {
  final Color fg;
  final Color bg;

  const _StatusStyle({required this.fg, required this.bg});
}
