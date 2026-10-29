import 'dart:convert';

class CartItem {
  final int productId;
  final String productName;
  final String? sku;
  final String? barcode;
  final double unitPrice;
  final double buyingPrice;
  final String unit;
  int quantity;
  final int maxStock;

  CartItem({
    required this.productId,
    required this.productName,
    this.sku,
    this.barcode,
    required this.unitPrice,
    required this.buyingPrice,
    this.unit = 'Pcs',
    this.quantity = 1,
    required this.maxStock,
  });

  double get subtotal => unitPrice * quantity;
  double get totalCost => buyingPrice * quantity;
  double get profit => subtotal - totalCost;

  Map<String, dynamic> toMap() {
    return {
      'product_id': productId,
      'product_name': productName,
      'sku': sku,
      'barcode': barcode,
      'unit_price': unitPrice,
      'buying_price': buyingPrice,
      'unit': unit,
      'quantity': quantity,
      'subtotal': subtotal,
      'profit': profit,
    };
  }

  factory CartItem.fromMap(Map<String, dynamic> map) {
    return CartItem(
      productId: map['product_id'] ?? 0,
      productName: map['product_name'] ?? '',
      sku: map['sku'],
      barcode: map['barcode'],
      unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
      buyingPrice: (map['buying_price'] as num?)?.toDouble() ?? 0.0,
      unit: map['unit'] ?? 'Pcs',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      maxStock: 999999,
    );
  }

  static String encodeList(List<CartItem> items) {
    return jsonEncode(items.map((i) => i.toMap()).toList());
  }

  static List<CartItem> decodeList(String? jsonString) {
    if (jsonString == null || jsonString.isEmpty) return [];
    try {
      final List decoded = jsonDecode(jsonString);
      return decoded.map((item) => CartItem.fromMap(item as Map<String, dynamic>)).toList();
    } catch (e) {
      return [];
    }
  }
}
