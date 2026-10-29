class Customer {
  int? id;
  String name;
  String? phone;
  String? email;
  String? address;
  double outstandingBalance;
  double totalSpent;
  DateTime createdAt;

  Customer({
    this.id,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.outstandingBalance = 0,
    this.totalSpent = 0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'email': email,
      'address': address,
      'outstanding_balance': outstandingBalance,
      'total_spent': totalSpent,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Customer.fromMap(Map<String, dynamic> map) {
    return Customer(
      id: map['id'],
      name: map['name'] ?? '',
      phone: map['phone'],
      email: map['email'],
      address: map['address'],
      outstandingBalance: (map['outstanding_balance'] as num?)?.toDouble() ?? 0.0,
      totalSpent: (map['total_spent'] as num?)?.toDouble() ?? 0.0,
      createdAt: map['created_at'] != null ? DateTime.parse(map['created_at']) : DateTime.now(),
    );
  }
}

class CustomerPayment {
  int? id;
  int customerId;
  double amount;
  String paymentMethod;
  DateTime paymentDate;
  String? notes;
  DateTime createdAt;

  CustomerPayment({
    this.id,
    required this.customerId,
    required this.amount,
    this.paymentMethod = 'Cash',
    DateTime? paymentDate,
    this.notes,
    DateTime? createdAt,
  })  : paymentDate = paymentDate ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'customer_id': customerId,
      'amount': amount,
      'payment_method': paymentMethod,
      'payment_date': paymentDate.toIso8601String(),
      'notes': notes,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory CustomerPayment.fromMap(Map<String, dynamic> map) {
    return CustomerPayment(
      id: map['id'],
      customerId: map['customer_id'] ?? 0,
      amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: map['payment_method'] ?? 'Cash',
      paymentDate: map['payment_date'] != null ? DateTime.parse(map['payment_date']) : DateTime.now(),
      notes: map['notes'],
      createdAt: map['created_at'] != null ? DateTime.parse(map['created_at']) : DateTime.now(),
    );
  }
}
