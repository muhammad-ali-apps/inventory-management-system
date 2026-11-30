import 'package:flutter/material.dart';
import '../models/investment_model.dart';
import '../database/investment_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class InvestmentsScreen extends StatefulWidget {
  const InvestmentsScreen({super.key});

  @override
  _InvestmentsScreenState createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen> {
  final InvestmentRepository _investmentRepo = InvestmentRepository();
  List<Investment> _investments = [];
  List<Investment> _filteredInvestments = [];
  bool _isLoading = true;
  String _selectedFilter = 'all';
  double _totalAmount = 0;

  @override
  void initState() {
    super.initState();
    _loadInvestments();
  }

  Future<void> _loadInvestments() async {
    setState(() => _isLoading = true);
    try {
      List<Investment> investments = await _investmentRepo.getAllInvestments();

      double total = 0;
      for (var inv in investments) {
        total += inv.amount;
      }

      setState(() {
        _investments = investments;
        _filteredInvestments = investments;
        _totalAmount = total;
        _isLoading = false;
      });
      _filterInvestments(_selectedFilter);
    } catch (e) {
      print("Error loading investments: $e");
      setState(() => _isLoading = false);
    }
  }

  void _filterInvestments(String type) {
    setState(() {
      _selectedFilter = type;
      if (type == 'all') {
        _filteredInvestments = _investments;
      } else {
        _filteredInvestments = _investments
            .where((inv) => inv.type == type)
            .toList();
      }
    });
  }

  IconData _getTypeIcon(String type) {
    switch (type) {
      case 'product_purchase':
        return Icons.shopping_bag_rounded;
      case 'expense':
        return Icons.receipt_long_rounded;
      case 'other':
        return Icons.account_balance_wallet_rounded;
      default:
        return Icons.attach_money_rounded;
    }
  }

  Color _getTypeColor(String type) {
    switch (type) {
      case 'product_purchase':
        return Colors.purple;
      case 'expense':
        return Colors.orange;
      case 'other':
        return Colors.teal;
      default:
        return AppColors.primary;
    }
  }

  String _formatType(String type) {
    switch (type) {
      case 'product_purchase':
        return 'Product Stock Purchase';
      case 'expense':
        return 'Operating Expense';
      case 'other':
        return 'General Investment';
      default:
        return type.toUpperCase();
    }
  }

  Future<void> _deleteInvestment(Investment investment) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: Text('Delete Investment Record?'),
          content: Text(
            'Are you sure you want to delete "${investment.description}" (Rs ${investment.amount.toStringAsFixed(2)})?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.danger,
              ),
              child: Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm == true && investment.id != null) {
      await _investmentRepo.deleteInvestment(investment.id!);
      _loadInvestments();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Investment record deleted successfully'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final productTotal = _investments
        .where((i) => i.type == 'product_purchase')
        .fold(0.0, (sum, i) => sum + i.amount);
    final expenseTotal = _investments
        .where((i) => i.type == 'expense')
        .fold(0.0, (sum, i) => sum + i.amount);

    return ResponsiveScaffold(
      title: 'Investments & Expenses',
      currentRoute: '/investments',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadInvestments,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pushNamed(
            context,
            '/add_investment',
          ).then((_) => _loadInvestments());
        },
        icon: Icon(Icons.add_rounded),
        label: Text('Add Investment'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Summary Cards Container
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _buildSummaryCard(
                              'Total Capital',
                              'Rs ${_totalAmount.toStringAsFixed(0)}',
                              AppColors.primary,
                              Icons.account_balance_wallet_rounded,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _buildSummaryCard(
                              'Product Purchases',
                              'Rs ${productTotal.toStringAsFixed(0)}',
                              Colors.purple,
                              Icons.shopping_bag_rounded,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _buildSummaryCard(
                              'Operating Expenses',
                              'Rs ${expenseTotal.toStringAsFixed(0)}',
                              Colors.orange,
                              Icons.receipt_long_rounded,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 14),
                      // Filter Pills
                      Row(
                        children: [
                          _buildFilterPill('All Entries', 'all'),
                          SizedBox(width: 8),
                          _buildFilterPill(
                            'Product Purchases',
                            'product_purchase',
                          ),
                          SizedBox(width: 8),
                          _buildFilterPill('Expenses', 'expense'),
                          SizedBox(width: 8),
                          _buildFilterPill('Other Capital', 'other'),
                        ],
                      ),
                    ],
                  ),
                ),

                Divider(color: AppColors.cardBorder, height: 1),

                // Investment List
                Expanded(
                  child: _filteredInvestments.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.account_balance_wallet_outlined,
                                size: 60,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No investment records found',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(
                                    context,
                                    '/add_investment',
                                  ).then((_) => _loadInvestments());
                                },
                                icon: Icon(Icons.add_rounded),
                                label: Text('Add Investment / Expense'),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadInvestments,
                          color: AppColors.primary,
                          child: ListView.builder(
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                            itemCount: _filteredInvestments.length,
                            itemBuilder: (context, index) {
                              return _buildInvestmentCard(
                                _filteredInvestments[index],
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildSummaryCard(
    String label,
    String value,
    Color color,
    IconData icon,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPill(String label, String filterKey) {
    final isSelected = _selectedFilter == filterKey;
    return InkWell(
      onTap: () => _filterInvestments(filterKey),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.cardBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildInvestmentCard(Investment investment) {
    final typeColor = _getTypeColor(investment.type);
    final typeIcon = _getTypeIcon(investment.type);
    final dateStr =
        "${investment.date.day}/${investment.date.month}/${investment.date.year}";

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(typeIcon, color: typeColor, size: 20),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          investment.description,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: typeColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _formatType(investment.type),
                          style: TextStyle(
                            color: typeColor,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Date: $dateStr',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Rs ${investment.amount.toStringAsFixed(2)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.danger,
                  ),
                  onPressed: () => _deleteInvestment(investment),
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(),
                  tooltip: 'Delete Entry',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
