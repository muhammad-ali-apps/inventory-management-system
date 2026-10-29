import 'dart:io';
import 'package:flutter/material.dart';
import '../models/product_model.dart';
import '../database/product_repository.dart';
import '../utils/constants.dart';
import '../widgets/responsive_scaffold.dart';
import '../widgets/product_form_dialog.dart';

class ProductsScreen extends StatefulWidget {
  @override
  _ProductsScreenState createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final ProductRepository _productRepo = ProductRepository();
  List<Product> _products = [];
  List<Product> _filteredProducts = [];
  List<String> _categories = [];
  bool _isLoading = true;
  String _searchQuery = '';
  String _selectedCategory = 'All';
  String _selectedStatus = 'All'; // All, In Stock, Low Stock, Out of Stock
  bool _isGridView = false;

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    setState(() => _isLoading = true);
    try {
      final products = await _productRepo.getAllProducts();
      final categories = await _productRepo.getCategories();
      setState(() {
        _products = products;
        _categories = categories;
        _isLoading = false;
      });
      _applyFilters();
    } catch (e) {
      print("Error loading products: $e");
      setState(() => _isLoading = false);
    }
  }

  void _applyFilters() {
    setState(() {
      _filteredProducts = _products.where((p) {
        // Search
        final matchesSearch = _searchQuery.isEmpty ||
            p.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
            (p.sku?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase()) ||
            (p.barcode?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase()) ||
            (p.category?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase()) ||
            (p.brand?.toLowerCase() ?? '').contains(_searchQuery.toLowerCase());

        // Category
        final matchesCategory = _selectedCategory == 'All' || p.category == _selectedCategory;

        // Status
        bool matchesStatus = true;
        if (_selectedStatus == 'In Stock') {
          matchesStatus = p.currentQuantity >= p.minStockLevel;
        } else if (_selectedStatus == 'Low Stock') {
          matchesStatus = p.currentQuantity < p.minStockLevel && p.currentQuantity > 0;
        } else if (_selectedStatus == 'Out of Stock') {
          matchesStatus = p.currentQuantity <= 0;
        }

        return matchesSearch && matchesCategory && matchesStatus;
      }).toList();
    });
  }

  void _onSearchChanged(String query) {
    _searchQuery = query;
    _applyFilters();
  }

  Color _getStockColor(Product product) {
    if (product.currentQuantity <= 0) return AppColors.danger;
    if (product.currentQuantity < product.minStockLevel) return AppColors.warning;
    if (product.currentQuantity > product.maxStockLevel) return AppColors.info;
    return AppColors.success;
  }

  String _getStockStatus(Product product) {
    if (product.currentQuantity <= 0) return 'Out of Stock';
    if (product.currentQuantity < product.minStockLevel) return 'Low Stock';
    if (product.currentQuantity > product.maxStockLevel) return 'Over Stock';
    return 'In Stock';
  }

  void _openAddProduct() {
    ProductFormDialog.show(context, onSaved: _loadProducts);
  }

  void _openEditProduct(Product product) {
    ProductFormDialog.show(context, product: product, onSaved: _loadProducts);
  }

  Future<void> _deleteProduct(Product product) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: AppColors.danger),
              SizedBox(width: 8),
              Text('Delete Product?'),
            ],
          ),
          content: Text('Are you sure you want to permanently delete "${product.name}"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
              child: Text('Delete Product'),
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
        final marginPct = product.buyingPrice > 0 ? (profitPerItem / product.buyingPrice) * 100 : 0.0;
        final variants = product.variants;

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          titlePadding: EdgeInsets.all(16),
          contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          title: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: product.imagePath != null && File(product.imagePath!).existsSync()
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(File(product.imagePath!), fit: BoxFit.cover),
                      )
                    : Icon(Icons.inventory_2_rounded, color: AppColors.primary),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${product.brand ?? "Brand N/A"} • ${product.category ?? "General"}',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Divider(color: AppColors.cardBorder),
                  _buildDetailRow('SKU Code', product.sku ?? 'Not set'),
                  _buildDetailRow('Barcode / IMEI', product.barcode ?? 'Not set'),
                  _buildDetailRow('Unit of Measure', product.unit),
                  _buildDetailRow('Current Stock', '${product.currentQuantity} ${product.unit}'),
                  _buildDetailRow('Stock Status', _getStockStatus(product)),
                  _buildDetailRow('Min Alert Level', '${product.minStockLevel} ${product.unit}'),
                  _buildDetailRow('Max Threshold', '${product.maxStockLevel} ${product.unit}'),
                  _buildDetailRow('Cost Price', 'Rs ${product.buyingPrice.toStringAsFixed(2)}'),
                  _buildDetailRow('Selling Price', 'Rs ${product.sellingPrice.toStringAsFixed(2)}'),
                  _buildDetailRow('Margin / Item', '+Rs ${profitPerItem.toStringAsFixed(2)} (${marginPct.toStringAsFixed(1)}%)'),
                  _buildDetailRow('Total Stock Value', 'Rs ${stockVal.toStringAsFixed(2)}'),
                  if (variants.isNotEmpty) ...[
                    SizedBox(height: 8),
                    Text('Variants:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary)),
                    SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: variants.map((v) => Chip(
                        label: Text('${v.name}: ${v.value}', style: TextStyle(fontSize: 11)),
                        backgroundColor: AppColors.surfaceSubtle,
                      )).toList(),
                    ),
                  ],
                  if (product.description != null && product.description!.isNotEmpty) ...[
                    SizedBox(height: 8),
                    Text('Notes / Specs:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary)),
                    Text(product.description!, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ],
              ),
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
                _openEditProduct(product);
              },
              icon: Icon(Icons.edit_rounded, size: 16),
              label: Text('Edit Product'),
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
            width: 130,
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
    final inStockCount = _products.where((p) => p.currentQuantity >= p.minStockLevel).length;
    final lowStockCount = _products.where((p) => p.currentQuantity < p.minStockLevel && p.currentQuantity > 0).length;
    final outOfStockCount = _products.where((p) => p.currentQuantity <= 0).length;

    return ResponsiveScaffold(
      title: 'Products & Inventory Catalog',
      currentRoute: '/products',
      actions: [
        IconButton(
          icon: Icon(_isGridView ? Icons.view_list_rounded : Icons.grid_view_rounded),
          tooltip: _isGridView ? 'Switch to List View' : 'Switch to Grid View',
          onPressed: () => setState(() => _isGridView = !_isGridView),
        ),
        IconButton(
          icon: Icon(Icons.refresh_rounded),
          tooltip: 'Refresh',
          onPressed: _loadProducts,
        ),
        SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddProduct,
        icon: Icon(Icons.add_rounded),
        label: Text('Add Product'),
        backgroundColor: AppColors.primary,
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Column(
              children: [
                // Top Search and Quick Stats Bar
                Container(
                  color: Colors.white,
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [
                      // Quick Summary Stats Row
                      Row(
                        children: [
                          _buildStatBox('Total Catalog', '${_products.length}', AppColors.primary, () {
                            setState(() => _selectedStatus = 'All');
                            _applyFilters();
                          }),
                          SizedBox(width: 10),
                          _buildStatBox('In Stock', '$inStockCount', AppColors.success, () {
                            setState(() => _selectedStatus = 'In Stock');
                            _applyFilters();
                          }),
                          SizedBox(width: 10),
                          _buildStatBox('Low Stock', '$lowStockCount', AppColors.warning, () {
                            setState(() => _selectedStatus = 'Low Stock');
                            _applyFilters();
                          }),
                          SizedBox(width: 10),
                          _buildStatBox('Out of Stock', '$outOfStockCount', AppColors.danger, () {
                            setState(() => _selectedStatus = 'Out of Stock');
                            _applyFilters();
                          }),
                        ],
                      ),
                      SizedBox(height: 14),

                      // Search Bar & Filter Row
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              onChanged: _onSearchChanged,
                              style: TextStyle(color: AppColors.textPrimary, fontSize: 14),
                              decoration: InputDecoration(
                                hintText: 'Search by name, SKU, barcode, brand, or category...',
                                prefixIcon: Icon(Icons.search_rounded, color: AppColors.primary),
                                suffixIcon: _searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: Icon(Icons.clear_rounded),
                                        onPressed: () {
                                          _onSearchChanged('');
                                        },
                                      )
                                    : null,
                                contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                          ),
                          if (_categories.isNotEmpty) ...[
                            SizedBox(width: 12),
                            Container(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.cardBorder),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _selectedCategory,
                                  icon: Icon(Icons.filter_list_rounded, color: AppColors.primary),
                                  items: ['All', ..._categories].map((c) => DropdownMenuItem(value: c, child: Text(c, style: TextStyle(fontSize: 13, color: AppColors.textPrimary)))).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _selectedCategory = val);
                                      _applyFilters();
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                Divider(color: AppColors.cardBorder, height: 1),

                // Products View (List or Grid)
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
                              SizedBox(height: 12),
                              ElevatedButton.icon(
                                onPressed: _openAddProduct,
                                icon: Icon(Icons.add_rounded),
                                label: Text('Add First Product'),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadProducts,
                          color: AppColors.primary,
                          child: _isGridView
                              ? GridView.builder(
                                  padding: EdgeInsets.all(16),
                                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 320,
                                    mainAxisExtent: 220,
                                    crossAxisSpacing: 14,
                                    mainAxisSpacing: 14,
                                  ),
                                  itemCount: _filteredProducts.length,
                                  itemBuilder: (context, index) => _buildProductGridCard(_filteredProducts[index]),
                                )
                              : ListView.builder(
                                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  itemCount: _filteredProducts.length,
                                  itemBuilder: (context, index) => _buildProductCard(_filteredProducts[index]),
                                ),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildStatBox(String label, String value, Color color, VoidCallback onTap) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 8, horizontal: 8),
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
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showProductDetails(product),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              // Product Image or Initial Icon
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: product.imagePath != null && File(product.imagePath!).existsSync()
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(File(product.imagePath!), fit: BoxFit.cover),
                      )
                    : Center(
                        child: Text(
                          product.name.isNotEmpty ? product.name[0].toUpperCase() : 'P',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: statusColor,
                          ),
                        ),
                      ),
              ),
              SizedBox(width: 14),

              // Product Info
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                    SizedBox(height: 3),
                    Row(
                      children: [
                        if (product.brand != null && product.brand!.isNotEmpty)
                          Text('${product.brand} • ', style: TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                        Text('${product.category ?? "General"}', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        if (product.sku != null && product.sku!.isNotEmpty)
                          Text(' • SKU: ${product.sku}', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Stock: ${product.currentQuantity} ${product.unit} • Sell: Rs ${product.sellingPrice.toStringAsFixed(0)} • Cost: Rs ${product.buyingPrice.toStringAsFixed(0)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),

              SizedBox(width: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.edit_rounded, color: AppColors.primary, size: 20),
                    tooltip: 'Edit Stock / Product',
                    onPressed: () => _openEditProduct(product),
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

  Widget _buildProductGridCard(Product product) {
    final statusColor = _getStockColor(product);
    final statusText = _getStockStatus(product);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _showProductDetails(product),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(color: statusColor, fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Row(
                    children: [
                      IconButton(
                        icon: Icon(Icons.edit_rounded, color: AppColors.primary, size: 18),
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(),
                        tooltip: 'Edit',
                        onPressed: () => _openEditProduct(product),
                      ),
                      SizedBox(width: 8),
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 18),
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(),
                        tooltip: 'Delete',
                        onPressed: () => _deleteProduct(product),
                      ),
                    ],
                  ),
                ],
              ),
              SizedBox(height: 8),
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: product.imagePath != null && File(product.imagePath!).existsSync()
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(File(product.imagePath!), fit: BoxFit.cover),
                            )
                          : Center(
                              child: Text(
                                product.name.isNotEmpty ? product.name[0].toUpperCase() : 'P',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: statusColor),
                              ),
                            ),
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            product.name,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${product.brand ?? ""}',
                            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Stock', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                      Text('${product.currentQuantity} ${product.unit}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.textPrimary)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('Sale Price', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                      Text('Rs ${product.sellingPrice.toStringAsFixed(0)}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary)),
                    ],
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
