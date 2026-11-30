import 'dart:convert';
import 'compatibility_models.dart';

class ProductVariant {
  final String name; // e.g. "Color", "Connector", "Wattage"
  final String value; // e.g. "Black", "USB-C", "65W"
  final double? priceAdjustment;

  ProductVariant({
    required this.name,
    required this.value,
    this.priceAdjustment,
  });

  Map<String, dynamic> toMap() => {
        'name': name,
        'value': value,
        'price_adjustment': priceAdjustment,
      };

  factory ProductVariant.fromMap(Map<String, dynamic> map) => ProductVariant(
        name: map['name'] ?? '',
        value: map['value'] ?? '',
        priceAdjustment: (map['price_adjustment'] as num?)?.toDouble(),
      );
}

class Product {
  int? id;
  String name;
  String? sku;
  String? barcode;
  String? category;
  String? brand;
  String unit;
  int currentQuantity;
  int minStockLevel;
  int maxStockLevel;
  double buyingPrice;
  double sellingPrice;
  String? imagePath;
  String? variantsJson;
  String? description;
  String deviceType; // 'mobile', 'laptop', 'universal'
  String? specificationsJson;
  DateTime createdAt;
  DateTime updatedAt;

  Product({
    this.id,
    required this.name,
    this.sku,
    this.barcode,
    this.category,
    this.brand,
    this.unit = 'Pcs',
    required this.currentQuantity,
    this.minStockLevel = 5,
    this.maxStockLevel = 100,
    required this.buyingPrice,
    required this.sellingPrice,
    this.imagePath,
    this.variantsJson,
    this.description,
    this.deviceType = 'universal',
    this.specificationsJson,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  // Convenience aliases
  double get costPrice => buyingPrice;
  double get salePrice => sellingPrice;

  ProductSpecifications get specifications =>
      ProductSpecifications.fromJsonString(specificationsJson);

  set specifications(ProductSpecifications specs) {
    specificationsJson = specs.toJsonString();
  }

  String get deviceTypeLabel {
    switch (deviceType) {
      case 'mobile':
        return 'Mobile';
      case 'laptop':
        return 'Laptop';
      default:
        return 'Universal';
    }
  }

  List<ProductVariant> get variants {
    if (variantsJson == null || variantsJson!.trim().isEmpty) return [];
    try {
      final List decoded = jsonDecode(variantsJson!);
      return decoded
          .map((v) => ProductVariant.fromMap(v as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  set variants(List<ProductVariant> list) {
    variantsJson = jsonEncode(list.map((v) => v.toMap()).toList());
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'sku': sku,
      'barcode': barcode,
      'category': category,
      'brand': brand,
      'unit': unit,
      'current_quantity': currentQuantity,
      'min_stock_level': minStockLevel,
      'max_stock_level': maxStockLevel,
      'buying_price': buyingPrice,
      'selling_price': sellingPrice,
      'image_path': imagePath,
      'variants_json': variantsJson,
      'description': description,
      'device_type': deviceType,
      'specifications_json': specificationsJson,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: map['id'],
      name: map['name'] ?? '',
      sku: map['sku'],
      barcode: map['barcode'],
      category: map['category'],
      brand: map['brand'],
      unit: map['unit'] ?? 'Pcs',
      currentQuantity: (map['current_quantity'] as num?)?.toInt() ?? 0,
      minStockLevel: (map['min_stock_level'] as num?)?.toInt() ?? 5,
      maxStockLevel: (map['max_stock_level'] as num?)?.toInt() ?? 100,
      buyingPrice: (map['buying_price'] as num?)?.toDouble() ?? 0.0,
      sellingPrice: (map['selling_price'] as num?)?.toDouble() ?? 0.0,
      imagePath: map['image_path'],
      variantsJson: map['variants_json'],
      description: map['description'],
      deviceType: (map['device_type'] as String?)?.trim().isNotEmpty == true
          ? (map['device_type'] as String).trim()
          : 'universal',
      specificationsJson: map['specifications_json']?.toString(),
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'])
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'])
          : DateTime.now(),
    );
  }

  // Stock status
  String get stockStatus {
    if (currentQuantity <= 0) return 'Out of Stock';
    if (currentQuantity < minStockLevel) return 'Low Stock';
    if (currentQuantity > maxStockLevel) return 'Over Stock';
    return 'In Stock';
  }

  int get stockColor {
    if (currentQuantity <= 0) return 0xFFE11D48; // Rose
    if (currentQuantity < minStockLevel) return 0xFFD97706; // Amber
    if (currentQuantity > maxStockLevel) return 0xFF0284C7; // Sky
    return 0xFF059669; // Emerald
  }
}
