import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';

class ProductsScreen extends StatefulWidget {
  @override
  _ProductsScreenState createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final ProductRepository _productRepo = ProductRepository();
  List<Product> _products = [];
  List<Product> _filteredProducts = [];
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    setState(() => _isLoading = true);
    try {
      List<Product> products = await _productRepo.getAllProducts();
      setState(() {
        _products = products;
        _filteredProducts = products;
        _isLoading = false;
      });
    } catch (e) {
      print("Error loading products: $e");
      setState(() => _isLoading = false);
    }
  }

  void _searchProducts(String query) {
    setState(() {
      _searchQuery = query;
      if (query.isEmpty) {
        _filteredProducts = _products;
      } else {
        _filteredProducts = _products.where((product) {
          return product.name.toLowerCase().contains(query.toLowerCase()) ||
              (product.category?.toLowerCase() ?? '').contains(query.toLowerCase()) ||
              (product.barcode?.toLowerCase() ?? '').contains(query.toLowerCase());
        }).toList();
      }
    });
  }

  Color _getStockColor(Product product) {
    if (product.currentQuantity <= 0) return AppColors.stockOut;
    if (product.currentQuantity < product.minStockLevel) return AppColors.danger;
    if (product.currentQuantity > product.maxStockLevel) return AppColors.warning;
    return AppColors.success;
  }

  String _getStockStatus(Product product) {
    if (product.currentQuantity <= 0) return 'Out of Stock';
    if (product.currentQuantity < product.minStockLevel) return 'Low Stock';
    if (product.currentQuantity > product.maxStockLevel) return 'Over Stock';
    return 'In Stock';
  }

  Future<void> _editProduct(Product product) async {
    final nameController = TextEditingController(text: product.name);
    final categoryController = TextEditingController(text: product.category ?? '');
    final quantityController = TextEditingController(text: product.currentQuantity.toString());
    final minStockController = TextEditingController(text: product.minStockLevel.toString());
    final maxStockController = TextEditingController(text: product.maxStockLevel.toString());
    final buyPriceController = TextEditingController(text: product.buyingPrice.toString());
    final sellPriceController = TextEditingController(text: product.sellingPrice.toString());

    await showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Edit Product', style: TextStyle(fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(labelText: 'Product Name *'),
                ),
                SizedBox(height: 10),
                TextField(
                  controller: categoryController,
                  decoration: InputDecoration(labelText: 'Category'),
                ),
                SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: quantityController,
                        decoration: InputDecoration(labelText: 'Stock Qty'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: minStockController,
                        decoration: InputDecoration(labelText: 'Min Stock'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 10),
                TextField(
                  controller: maxStockController,
                  decoration: InputDecoration(labelText: 'Max Stock Threshold'),
                  keyboardType: TextInputType.number,
                ),
                SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: buyPriceController,
                        decoration: InputDecoration(labelText: 'Buying Price (Rs)'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: sellPriceController,
                        decoration: InputDecoration(labelText: 'Selling Price (Rs)'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                Product updatedProduct = Product(
                  id: product.id,
                  name: nameController.text.trim(),
                  category: categoryController.text.trim().isEmpty ? null : categoryController.text.trim(),
                  currentQuantity: int.tryParse(quantityController.text) ?? 0,
                  minStockLevel: int.tryParse(minStockController.text) ?? 5,
                  maxStockLevel: int.tryParse(maxStockController.text) ?? 100,
                  buyingPrice: double.tryParse(buyPriceController.text) ?? 0,
                  sellingPrice: double.tryParse(sellPriceController.text) ?? 0,
                  description: product.description,
                  barcode: product.barcode,
                  createdAt: product.createdAt,
                );

                await _productRepo.updateProduct(updatedProduct);
                _loadProducts();
                if (!context.mounted) return;
                Navigator.pop(context);

                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Product updated successfully'),
                    backgroundColor: AppColors.secondary,
                  ),
                );
              },
              child: Text('Save Changes'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteProduct(Product product) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Delete Product?'),
          content: Text('Are you sure you want to remove "${product.name}" from inventory?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirm == true && product.id != null) {
      await _productRepo.deleteProduct(product.id!);
      _loadProducts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Product deleted successfully'),
          backgroundColor: AppColors.secondary,
        ),
      );
    }
  }

  void _showProductDetails(Product product) {
    showDialog(
      context: context,
      builder: (context) {
        final stockVal = product.currentQuantity * product.buyingPrice;
        final profitPerItem = product.sellingPrice - product.buyingPrice;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.inventory_2_rounded, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  product.name,
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDetailRow('Category', product.category ?? 'Unassigned'),
                _buildDetailRow('Current Stock', '${product.currentQuantity} units'),
                _buildDetailRow('Stock Status', _getStockStatus(product)),
                _buildDetailRow('Min Threshold', '${product.minStockLevel} units'),
                _buildDetailRow('Max Threshold', '${product.maxStockLevel} units'),
                _buildDetailRow('Buying Price', 'Rs ${product.buyingPrice.toStringAsFixed(2)}'),
                _buildDetailRow('Selling Price', 'Rs ${product.sellingPrice.toStringAsFixed(2)}'),
                _buildDetailRow('Total Stock Value', 'Rs ${stockVal.toStringAsFixed(2)}'),
                _buildDetailRow('Margin / Item', '+Rs ${profitPerItem.toStringAsFixed(2)}'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Close'),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _editProduct(product);
              },
              icon: Icon(Icons.edit_rounded, size: 16),
              label: Text('Edit'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(
              '$label:',
              style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.textSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inStockCount = _products.where((p) => p.currentQuantity > 0).length;
    final lowStockCount = _products.where((p) => p.currentQuantity < p.minStockLevel && p.currentQuantity > 0).length;
    final outOfStockCount = _products.where((p) => p.currentQuantity == 0).length;

    return ResponsiveScaffold(
      title: 'Products & Inventory',
      currentRoute: '/products',
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadProducts,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.pushNamed(context, '/add_product').then((_) => _loadProducts());
        },
        icon: Icon(Icons.add_rounded),
        label: Text('Add Product'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Search and Filters Header
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      // Quick Summary Stats Row
                      Row(
                        children: [
                          _buildStatBox('Total Catalog', '${_products.length}', AppColors.primary),
                          SizedBox(width: 10),
                          _buildStatBox('In Stock', '$inStockCount', AppColors.success),
                          SizedBox(width: 10),
                          _buildStatBox('Low Stock', '$lowStockCount', AppColors.warning),
                          SizedBox(width: 10),
                          _buildStatBox('Out of Stock', '$outOfStockCount', AppColors.danger),
                        ],
                      ),
                      SizedBox(height: 14),
                      TextField(
                        onChanged: _searchProducts,
                        decoration: InputDecoration(
                          hintText: 'Search products by name, brand, category, or barcode...',
                          prefixIcon: Icon(Icons.search_rounded, color: AppColors.textSecondary),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: Icon(Icons.clear_rounded),
                                  onPressed: () => _searchProducts(''),
                                )
                              : null,
                          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        ),
                      ),
                    ],
                  ),
                ),

                Divider(color: AppColors.cardBorder, height: 1),

                // Products List
                Expanded(
                  child: _filteredProducts.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.inventory_2_outlined, size: 56, color: AppColors.textMuted),
                              SizedBox(height: 12),
                              Text(
                                _searchQuery.isNotEmpty
                                    ? 'No products matching "$_searchQuery"'
                                    : 'No products in inventory yet',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              SizedBox(height: 10),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.pushNamed(context, '/add_product').then((_) => _loadProducts());
                                },
                                icon: Icon(Icons.add_rounded),
                                label: Text('Add New Product'),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadProducts,
                          color: AppColors.primary,
                          child: ListView.builder(
                            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                            itemCount: _filteredProducts.length,
                            itemBuilder: (context, index) {
                              return _buildProductCard(_filteredProducts[index]);
                            },
                          ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildStatBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProductCard(Product product) {
    final statusColor = _getStockColor(product);
    final statusText = _getStockStatus(product);

    return Container(
      margin: EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showProductDetails(product),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(
                    product.name.isNotEmpty ? product.name[0].toUpperCase() : 'P',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: statusColor,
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
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withOpacity(0.12),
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
                      'Stock: ${product.currentQuantity} units • Category: ${product.category ?? "General"}',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Sell: Rs ${product.sellingPrice.toStringAsFixed(2)} • Buy: Rs ${product.buyingPrice.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.edit_rounded, color: AppColors.primary, size: 20),
                    tooltip: 'Edit Product',
                    onPressed: () => _editProduct(product),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
                    tooltip: 'Delete Product',
                    onPressed: () => _deleteProduct(product),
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
