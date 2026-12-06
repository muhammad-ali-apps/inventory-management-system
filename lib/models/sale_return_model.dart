import 'cart_item_model.dart';

class SaleReturn {
  int? id;
  int saleId;
  String invoiceNo;
  String customerName;
  double totalRefund;
  DateTime returnDate;
  String? reason;
  String? itemsJson;

  SaleReturn({
    this.id,
    required this.saleId,
    required this.invoiceNo,
    required this.customerName,
    required this.totalRefund,
    DateTime? returnDate,
    this.reason,
    this.itemsJson,
  }) : returnDate = returnDate ?? DateTime.now();

  List<CartItem> get returnedItems => CartItem.decodeList(itemsJson);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'sale_id': saleId,
      'invoice_no': invoiceNo,
      'customer_name': customerName,
      'total_refund': totalRefund,
      'return_date': returnDate.toIso8601String(),
      'reason': reason,
      'items_json': itemsJson,
    };
  }

  factory SaleReturn.fromMap(Map<String, dynamic> map) {
    return SaleReturn(
      id: map['id'],
      saleId: map['sale_id'] ?? 0,
      invoiceNo: map['invoice_no'] ?? '',
      customerName: map['customer_name'] ?? 'Walk-in Customer',
      totalRefund: (map['total_refund'] as num?)?.toDouble() ?? 0.0,
      returnDate: map['return_date'] != null ? DateTime.parse(map['return_date']) : DateTime.now(),
      reason: map['reason'],
      itemsJson: map['items_json'],
    );
  }
}
