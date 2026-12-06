import 'dart:convert';

class PurchaseItem {
  final int productId;
  final String productName;
  final int? variantId;
  final String? variantLabel;
  final String? sku;
  final int quantity;
  final double grossUnitCost;
  final double discountAmount;
  final double costPrice; // Effective net unit cost after discount
  final double subtotal;

  PurchaseItem({
    required this.productId,
    required this.productName,
    this.variantId,
    this.variantLabel,
    this.sku,
    required this.quantity,
    double? grossUnitCost,
    this.discountAmount = 0.0,
    required this.costPrice,
    required this.subtotal,
  }) : grossUnitCost = grossUnitCost ?? costPrice;

  bool get hasVariant =>
      variantId != null ||
      (variantLabel != null && variantLabel!.trim().isNotEmpty);

  String get displayName =>
      (variantLabel != null && variantLabel!.trim().isNotEmpty)
          ? '$productName (${variantLabel!.trim()})'
          : productName;

  PurchaseItem copyWith({
    int? productId,
    String? productName,
    int? variantId,
    String? variantLabel,
    String? sku,
    int? quantity,
    double? grossUnitCost,
    double? discountAmount,
    double? costPrice,
    double? subtotal,
  }) {
    return PurchaseItem(
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      variantId: variantId ?? this.variantId,
      variantLabel: variantLabel ?? this.variantLabel,
      sku: sku ?? this.sku,
      quantity: quantity ?? this.quantity,
      grossUnitCost: grossUnitCost ?? this.grossUnitCost,
      discountAmount: discountAmount ?? this.discountAmount,
      costPrice: costPrice ?? this.costPrice,
      subtotal: subtotal ?? this.subtotal,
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
      'quantity': quantity,
      'gross_unit_cost': grossUnitCost,
      'discount_amount': discountAmount,
      'cost_price': costPrice,
      'subtotal': subtotal,
    };
  }

  factory PurchaseItem.fromMap(Map<String, dynamic> map) {
    final parsedCostPrice = (map['cost_price'] as num?)?.toDouble() ?? 0.0;
    final parsedGrossUnitCost =
        (map['gross_unit_cost'] as num?)?.toDouble() ?? parsedCostPrice;
    final parsedDiscount = (map['discount_amount'] as num?)?.toDouble() ?? 0.0;
    final rawVariantLabel = map['variant_label']?.toString();
    return PurchaseItem(
      productId: (map['product_id'] as num?)?.toInt() ?? 0,
      productName: (map['product_name'] ?? '').toString(),
      variantId: (map['variant_id'] as num?)?.toInt(),
      variantLabel: (rawVariantLabel != null && rawVariantLabel.trim().isNotEmpty)
          ? rawVariantLabel.trim()
          : null,
      sku: map['sku']?.toString(),
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      grossUnitCost: parsedGrossUnitCost,
      discountAmount: parsedDiscount,
      costPrice: parsedCostPrice,
      subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
    );
  }

  static String encodeList(List<PurchaseItem> items) {
    return jsonEncode(items.map((i) => i.toMap()).toList());
  }

  static List<PurchaseItem> decodeList(String? jsonString) {
    if (jsonString == null || jsonString.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(PurchaseItem.fromMap)
            .toList();
      }
    } catch (_) {}
    return [];
  }
}

class Purchase {
  int? id;
  int? supplierId;
  String supplierName;
  String invoiceNo;
  double totalAmount;
  double paidAmount;
  double dueAmount;
  String paymentStatus; // Paid, Partial, Due
  String paymentMethod; // Cash, Bank, Credit
  DateTime purchaseDate;
  String? notes;
  List<PurchaseItem> items;

  Purchase({
    this.id,
    this.supplierId,
    required this.supplierName,
    required this.invoiceNo,
    required this.totalAmount,
    required this.paidAmount,
    required this.dueAmount,
    this.paymentStatus = 'Paid',
    this.paymentMethod = 'Cash',
    DateTime? purchaseDate,
    this.notes,
    required this.items,
  }) : purchaseDate = purchaseDate ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'supplier_id': supplierId,
      'supplier_name': supplierName,
      'invoice_no': invoiceNo,
      'total_amount': totalAmount,
      'paid_amount': paidAmount,
      'due_amount': dueAmount,
      'payment_status': paymentStatus,
      'payment_method': paymentMethod,
      'purchase_date': purchaseDate.toIso8601String(),
      'notes': notes,
      'items_json': jsonEncode(items.map((i) => i.toMap()).toList()),
    };
  }

  factory Purchase.fromMap(Map<String, dynamic> map) {
    List<PurchaseItem> parsedItems = [];
    if (map['items_json'] != null && map['items_json'].toString().isNotEmpty) {
      try {
        final List list = jsonDecode(map['items_json']);
        parsedItems = list.map((i) => PurchaseItem.fromMap(i as Map<String, dynamic>)).toList();
      } catch (_) {}
    }

    return Purchase(
      id: map['id'],
      supplierId: map['supplier_id'],
      supplierName: map['supplier_name'] ?? 'Unknown Supplier',
      invoiceNo: map['invoice_no'] ?? '',
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      paidAmount: (map['paid_amount'] as num?)?.toDouble() ?? 0.0,
      dueAmount: (map['due_amount'] as num?)?.toDouble() ?? 0.0,
      paymentStatus: map['payment_status'] ?? 'Paid',
      paymentMethod: map['payment_method'] ?? 'Cash',
      purchaseDate: map['purchase_date'] != null ? DateTime.parse(map['purchase_date']) : DateTime.now(),
      notes: map['notes'],
      items: parsedItems,
    );
  }
}

class PurchaseReturn {
  int? id;
  int? purchaseId;
  int? supplierId;
  String supplierName;
  double totalAmount;
  double payableReduced;
  double pendingRefundAmount;
  DateTime returnDate;
  String? reason;
  String? itemsJson;

  PurchaseReturn({
    this.id,
    this.purchaseId,
    this.supplierId,
    required this.supplierName,
    required this.totalAmount,
    this.payableReduced = 0.0,
    this.pendingRefundAmount = 0.0,
    DateTime? returnDate,
    this.reason,
    this.itemsJson,
  }) : returnDate = returnDate ?? DateTime.now();

  List<PurchaseItem> get returnedItems => PurchaseItem.decodeList(itemsJson);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'purchase_id': purchaseId,
      'supplier_id': supplierId,
      'supplier_name': supplierName,
      'total_amount': totalAmount,
      'payable_reduced': payableReduced,
      'pending_refund_amount': pendingRefundAmount,
      'return_date': returnDate.toIso8601String(),
      'reason': reason,
      'items_json': itemsJson,
    };
  }

  factory PurchaseReturn.fromMap(Map<String, dynamic> map) {
    return PurchaseReturn(
      id: (map['id'] as num?)?.toInt(),
      purchaseId: (map['purchase_id'] as num?)?.toInt(),
      supplierId: (map['supplier_id'] as num?)?.toInt(),
      supplierName: (map['supplier_name'] ?? '').toString(),
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      payableReduced: (map['payable_reduced'] as num?)?.toDouble() ?? 0.0,
      pendingRefundAmount:
          (map['pending_refund_amount'] as num?)?.toDouble() ?? 0.0,
      returnDate: map['return_date'] != null
          ? DateTime.parse(map['return_date'])
          : DateTime.now(),
      reason: map['reason']?.toString(),
      itemsJson: map['items_json']?.toString(),
    );
  }
}
