import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class InStocksScreen extends StatefulWidget {
  const InStocksScreen({super.key});

  @override
  _InStocksScreenState createState() => _InStocksScreenState();
}

class _InStocksScreenState extends State<InStocksScreen> {
  final ProductRepository _productRepo = ProductRepository();
  List<Product> _inStockProducts = [];
  List<Product> _normalStockProducts = [];
  List<Product> _overStockProducts = [];
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadInStockProducts();
  }

  Future<void> _loadInStockProducts() async {
    setState(() => _isLoading = true);
    try {
      final allProducts = await _productRepo.getAllProducts();

      final inStock = allProducts
          .where((product) => product.currentQuantity > 0)
          .toList();

      final normalStock = inStock.where((product) {
        return product.currentQuantity >= product.minStockLevel &&
            product.currentQuantity <= product.maxStockLevel;
      }).toList();

      final overStock = inStock.where((product) {
        return product.currentQuantity > product.maxStockLevel;
      }).toList();

      normalStock.sort(
        (a, b) => b.currentQuantity.compareTo(a.currentQuantity),
      );
      overStock.sort((a, b) => b.currentQuantity.compareTo(a.currentQuantity));

      setState(() {
        _inStockProducts = inStock;
        _normalStockProducts = normalStock;
        _overStockProducts = overStock;
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading in-stock products: $e");
      setState(() => _isLoading = false);
    }
  }

  List<Product> _getFilteredProducts(List<Product> products) {
    if (_searchQuery.isEmpty) return products;
    return products.where((product) {
      return product.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          (product.category?.toLowerCase() ?? '').contains(
            _searchQuery.toLowerCase(),
          );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filteredNormal = _getFilteredProducts(_normalStockProducts);
    final filteredOver = _getFilteredProducts(_overStockProducts);
    final totalValue = _inStockProducts.fold<double>(
      0,
      (sum, item) => sum + (item.currentQuantity * item.buyingPrice),
    );

    return ResponsiveScaffold(
      title: 'Active In-Stock Inventory',
      currentRoute: '/in_stocks',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadInStockProducts,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pushNamed(
            context,
            '/add_product',
          ).then((_) => _loadInStockProducts());
        },
        icon: Icon(Icons.add_rounded),
        label: Text('Add Stock'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _buildSummaryBox(
                              'Total In Stock',
                              '${_inStockProducts.length}',
                              AppColors.primary,
                              Icons.inventory_2_rounded,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _buildSummaryBox(
                              'Normal Stock',
                              '${_normalStockProducts.length}',
                              AppColors.success,
                              Icons.check_circle_rounded,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _buildSummaryBox(
                              'Over Stock',
                              '${_overStockProducts.length}',
                              AppColors.warning,
                              Icons.warning_rounded,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _buildSummaryBox(
                              'Inventory Value',
                              'Rs ${totalValue.toStringAsFixed(0)}',
                              Color(0xFF0284C7),
                              Icons.account_balance_wallet_rounded,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 14),
                      TextField(
                        onChanged: (val) => setState(() => _searchQuery = val),
                        decoration: InputDecoration(
                          hintText:
                              'Search active stock by product name or category...',
                          prefixIcon: Icon(Icons.search_rounded),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Divider(color: AppColors.cardBorder, height: 1),

                Expanded(
                  child: _inStockProducts.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 60,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 12),
                              Text(
                                'No In-Stock Products',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'All products have 0 quantity or none have been added yet.',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadInStockProducts,
                          color: AppColors.primary,
                          child: ListView(
                            padding: EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 14,
                            ),
                            children: [
                              if (filteredNormal.isNotEmpty) ...[
                                Row(
                                  children: [
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: AppColors.success,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Normal Stock (${filteredNormal.length})',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 8),
                                ...filteredNormal.map(
                                  (p) => _buildInStockProductCard(p, false),
                                ),
                                SizedBox(height: 18),
                              ],

                              if (filteredOver.isNotEmpty) ...[
                                Row(
                                  children: [
                                    Icon(
                                      Icons.warning_amber_rounded,
                                      color: AppColors.warning,
                                      size: 18,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Over Stock Notice (${filteredOver.length})',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFB45309),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 8),
                                ...filteredOver.map(
                                  (p) => _buildInStockProductCard(p, true),
                                ),
                              ],
                            ],
                          ),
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
    return Container(
      padding: EdgeInsets.symmetric(vertical: 10, horizontal: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 18),
          SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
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
    );
  }

  Widget _buildInStockProductCard(Product product, bool isOverStock) {
    final statusColor = isOverStock ? AppColors.warning : AppColors.success;
    final statusText = isOverStock ? 'OVER STOCK' : 'IN STOCK';
    final totalVal = product.currentQuantity * product.buyingPrice;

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
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isOverStock
                    ? Icons.inventory_2_rounded
                    : Icons.check_circle_outline_rounded,
                color: statusColor,
                size: 20,
              ),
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
                          product.name,
                          style: TextStyle(
                            fontSize: 15,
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
                          color: statusColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                            color: statusColor,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Available: ${product.currentQuantity} units • Min: ${product.minStockLevel} | Max: ${product.maxStockLevel}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Sell: Rs ${product.sellingPrice.toStringAsFixed(2)} • Buy: Rs ${product.buyingPrice.toStringAsFixed(2)} • Value: Rs ${totalVal.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10),
            ElevatedButton(
              onPressed: () {
                Navigator.pushNamed(context, '/add_sale');
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              child: Text('Sell (POS)'),
            ),
          ],
        ),
      ),
    );
  }
}
