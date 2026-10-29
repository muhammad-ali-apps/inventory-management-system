import 'dart:convert';

class PurchaseItem {
  final int productId;
  final String productName;
  final String? sku;
  final int quantity;
  final double costPrice;
  final double subtotal;

  PurchaseItem({
    required this.productId,
    required this.productName,
    this.sku,
    required this.quantity,
    required this.costPrice,
    required this.subtotal,
  });

  Map<String, dynamic> toMap() {
    return {
      'product_id': productId,
      'product_name': productName,
      'sku': sku,
      'quantity': quantity,
      'cost_price': costPrice,
      'subtotal': subtotal,
    };
  }

  factory PurchaseItem.fromMap(Map<String, dynamic> map) {
    return PurchaseItem(
      productId: map['product_id'] ?? 0,
      productName: map['product_name'] ?? '',
      sku: map['sku'],
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      costPrice: (map['cost_price'] as num?)?.toDouble() ?? 0.0,
      subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
    );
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
  DateTime returnDate;
  String? reason;
  String? itemsJson;

  PurchaseReturn({
    this.id,
    this.purchaseId,
    this.supplierId,
    required this.supplierName,
    required this.totalAmount,
    DateTime? returnDate,
    this.reason,
    this.itemsJson,
  }) : returnDate = returnDate ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'purchase_id': purchaseId,
      'supplier_id': supplierId,
      'supplier_name': supplierName,
      'total_amount': totalAmount,
      'return_date': returnDate.toIso8601String(),
      'reason': reason,
      'items_json': itemsJson,
    };
  }

  factory PurchaseReturn.fromMap(Map<String, dynamic> map) {
    return PurchaseReturn(
      id: map['id'],
      purchaseId: map['purchase_id'],
      supplierId: map['supplier_id'],
      supplierName: map['supplier_name'] ?? '',
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      returnDate: map['return_date'] != null ? DateTime.parse(map['return_date']) : DateTime.now(),
      reason: map['reason'],
      itemsJson: map['items_json'],
    );
  }
}
