import 'cart_item_model.dart';

class Sale {
  int? id;
  String? invoiceNo;
  int? customerId;
  int productId;
  String productName;
  int quantity;
  double unitPrice;
  double buyingPrice;
  double subtotal;
  double discount;
  double tax;
  double totalAmount;
  double paidAmount;
  double dueAmount;
  double profit;
  String paymentMethod; // Cash, Bank, Card, Udhaar, Partial
  String paymentStatus; // Paid, Partial, Udhaar
  DateTime saleDate;
  String? customerName;
  String? customerPhone;
  String? customerAddress;
  String? itemsJson;
  int isReturned; // 0 = no, 1 = returned

  Sale({
    this.id,
    this.invoiceNo,
    this.customerId,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    required this.buyingPrice,
    double? subtotal,
    this.discount = 0.0,
    this.tax = 0.0,
    required this.totalAmount,
    double? paidAmount,
    double? dueAmount,
    required this.profit,
    this.paymentMethod = 'Cash',
    this.paymentStatus = 'Paid',
    DateTime? saleDate,
    this.customerName,
    this.customerPhone,
    this.customerAddress,
    this.itemsJson,
    this.isReturned = 0,
  }) : subtotal = subtotal ?? totalAmount,
       paidAmount = paidAmount ?? totalAmount,
       dueAmount = dueAmount ?? 0.0,
       saleDate = saleDate ?? DateTime.now();

  List<CartItem> get cartItems {
    return CartItem.decodeList(itemsJson);
  }

  set cartItems(List<CartItem> items) {
    itemsJson = CartItem.encodeList(items);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'invoice_no': invoiceNo,
      'customer_id': customerId,
      'product_id': productId,
      'product_name': productName,
      'quantity': quantity,
      'unit_price': unitPrice,
      'buying_price': buyingPrice,
      'subtotal': subtotal,
      'discount': discount,
      'tax': tax,
      'total_amount': totalAmount,
      'paid_amount': paidAmount,
      'due_amount': dueAmount,
      'profit': profit,
      'payment_method': paymentMethod,
      'payment_status': paymentStatus,
      'sale_date': saleDate.toIso8601String(),
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'items_json': itemsJson,
      'is_returned': isReturned,
    };
  }

  factory Sale.fromMap(Map<String, dynamic> map) {
    return Sale(
      id: map['id'],
      invoiceNo: map['invoice_no'],
      customerId: map['customer_id'],
      productId: map['product_id'] ?? 0,
      productName: map['product_name'] ?? 'General Item',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
      buyingPrice: (map['buying_price'] as num?)?.toDouble() ?? 0.0,
      subtotal:
          (map['subtotal'] as num?)?.toDouble() ??
          (map['total_amount'] as num?)?.toDouble() ??
          0.0,
      discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
      tax: (map['tax'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (map['total_amount'] as num?)?.toDouble() ?? 0.0,
      paidAmount:
          (map['paid_amount'] as num?)?.toDouble() ??
          (map['total_amount'] as num?)?.toDouble() ??
          0.0,
      dueAmount: (map['due_amount'] as num?)?.toDouble() ?? 0.0,
      profit: (map['profit'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: map['payment_method'] ?? 'Cash',
      paymentStatus: map['payment_status'] ?? 'Paid',
      saleDate: map['sale_date'] != null
          ? DateTime.parse(map['sale_date'])
          : DateTime.now(),
      customerName: map['customer_name'],
      customerPhone: map['customer_phone'],
      customerAddress: map['customer_address'],
      itemsJson: map['items_json'],
      isReturned: (map['is_returned'] as num?)?.toInt() ?? 0,
    );
  }

  double get profitPercentage {
    if (buyingPrice == 0 || quantity == 0) return 0;
    return ((profit / (buyingPrice * quantity)) * 100);
  }
}
