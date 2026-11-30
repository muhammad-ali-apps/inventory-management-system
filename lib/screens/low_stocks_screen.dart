import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class LowStocksScreen extends StatefulWidget {
  const LowStocksScreen({super.key});

  @override
  _LowStocksScreenState createState() => _LowStocksScreenState();
}

class _LowStocksScreenState extends State<LowStocksScreen> {
  final ProductRepository _productRepo = ProductRepository();
  List<Product> _lowStockProducts = [];
  List<Product> _outOfStockProducts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadLowStockProducts();
  }

  Future<void> _loadLowStockProducts() async {
    setState(() => _isLoading = true);
    try {
      final allProducts = await _productRepo.getAllProducts();

      final lowStock = allProducts.where((product) {
        return product.currentQuantity < product.minStockLevel &&
            product.currentQuantity > 0;
      }).toList();

      final outOfStock = allProducts.where((product) {
        return product.currentQuantity == 0;
      }).toList();

      lowStock.sort((a, b) => a.currentQuantity.compareTo(b.currentQuantity));
      outOfStock.sort((a, b) => a.name.compareTo(b.name));

      setState(() {
        _lowStockProducts = lowStock;
        _outOfStockProducts = outOfStock;
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading low stock products: $e");
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalAlerts = _outOfStockProducts.length + _lowStockProducts.length;

    return ResponsiveScaffold(
      title: 'Stock Warning Alerts',
      currentRoute: '/low_stocks',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadLowStockProducts,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pushNamed(
            context,
            '/add_product',
          ).then((_) => _loadLowStockProducts());
        },
        icon: Icon(Icons.add_rounded),
        label: Text('Restock / Add Product'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : totalAlerts == 0
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.successLight,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 60,
                      color: AppColors.success,
                    ),
                  ),
                  SizedBox(height: 16),
                  Text(
                    'No Low Stock Alerts',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'All products are currently above minimum reorder levels.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  SizedBox(height: 20),
                  OutlinedButton(
                    onPressed: () => Navigator.pushNamed(context, '/products'),
                    child: Text('View Full Product Catalog'),
                  ),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Alert Summary
                  Container(
                    padding: EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildMetricTile(
                            'Out of Stock',
                            '${_outOfStockProducts.length}',
                            AppColors.danger,
                            Icons.error_outline_rounded,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 40,
                          color: AppColors.cardBorder,
                        ),
                        Expanded(
                          child: _buildMetricTile(
                            'Low Stock Alert',
                            '${_lowStockProducts.length}',
                            AppColors.warning,
                            Icons.warning_amber_rounded,
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 40,
                          color: AppColors.cardBorder,
                        ),
                        Expanded(
                          child: _buildMetricTile(
                            'Total Alerts',
                            '$totalAlerts',
                            AppColors.primary,
                            Icons.notifications_active_rounded,
                          ),
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: 20),

                  // Out of Stock Section
                  if (_outOfStockProducts.isNotEmpty) ...[
                    Row(
                      children: [
                        Icon(
                          Icons.dangerous_rounded,
                          color: AppColors.danger,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Out of Stock (${_outOfStockProducts.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.danger,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    ..._outOfStockProducts.map(
                      (p) => _buildAlertProductCard(p, true),
                    ),
                    SizedBox(height: 20),
                  ],

                  // Low Stock Section
                  if (_lowStockProducts.isNotEmpty) ...[
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.warning,
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Low Stock Warnings (${_lowStockProducts.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 10),
                    ..._lowStockProducts.map(
                      (p) => _buildAlertProductCard(p, false),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildMetricTile(
    String title,
    String value,
    Color color,
    IconData icon,
  ) {
    return Column(
      children: [
        Icon(icon, color: color, size: 22),
        SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          title,
          style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildAlertProductCard(Product product, bool isOutOfStock) {
    final needed = product.minStockLevel - product.currentQuantity;
    final color = isOutOfStock ? AppColors.danger : AppColors.warning;

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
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
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isOutOfStock
                    ? Icons.error_outline_rounded
                    : Icons.warning_rounded,
                color: color,
                size: 22,
              ),
            ),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Available: ${product.currentQuantity} pcs • Min Threshold: ${product.minStockLevel} pcs',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    'Reorder Needed: $needed unit(s)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pushNamed(
                  context,
                  '/products',
                ).then((_) => _loadLowStockProducts());
              },
              icon: Icon(Icons.edit_rounded, size: 14),
              label: Text('Edit / Restock'),
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                textStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
