import 'dart:convert';

class CartItem {
  final int productId;
  final int? variantId;
  final String? variantLabel;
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
    this.variantId,
    this.variantLabel,
    required this.productName,
    this.sku,
    this.barcode,
    required this.unitPrice,
    required this.buyingPrice,
    this.unit = 'Pcs',
    this.quantity = 1,
    required this.maxStock,
  });

  /// Unique cart identity combining parent product and optional variant.
  String get cartKey => '${productId}_${variantId ?? 0}';

  bool get hasVariant =>
      variantId != null ||
      (variantLabel != null && variantLabel!.trim().isNotEmpty);

  String get displayName =>
      (variantLabel != null && variantLabel!.trim().isNotEmpty)
          ? '$productName (${variantLabel!.trim()})'
          : productName;

  double get subtotal => unitPrice * quantity;
  double get totalCost => buyingPrice * quantity;
  double get profit => subtotal - totalCost;

  CartItem copyWith({
    int? productId,
    int? variantId,
    bool clearVariantId = false,
    String? variantLabel,
    bool clearVariantLabel = false,
    String? productName,
    String? sku,
    String? barcode,
    double? unitPrice,
    double? buyingPrice,
    String? unit,
    int? quantity,
    int? maxStock,
  }) {
    return CartItem(
      productId: productId ?? this.productId,
      variantId: clearVariantId ? null : (variantId ?? this.variantId),
      variantLabel: clearVariantLabel
          ? null
          : (variantLabel ?? this.variantLabel),
      productName: productName ?? this.productName,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      unitPrice: unitPrice ?? this.unitPrice,
      buyingPrice: buyingPrice ?? this.buyingPrice,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      maxStock: maxStock ?? this.maxStock,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'product_id': productId,
      if (variantId != null) 'variant_id': variantId,
      if (variantLabel != null && variantLabel!.trim().isNotEmpty)
        'variant_label': variantLabel!.trim(),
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
      productId: (map['product_id'] as num?)?.toInt() ?? 0,
      variantId: (map['variant_id'] as num?)?.toInt(),
      variantLabel: map['variant_label']?.toString(),
      productName: (map['product_name'] ?? '').toString(),
      sku: map['sku']?.toString(),
      barcode: map['barcode']?.toString(),
      unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
      buyingPrice: (map['buying_price'] as num?)?.toDouble() ?? 0.0,
      unit: (map['unit'] ?? 'Pcs').toString(),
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
      return decoded
          .map((item) => CartItem.fromMap(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      return [];
    }
  }
}
