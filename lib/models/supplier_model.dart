class Supplier {
  int? id;
  String name;
  String? company;
  String? phone;
  String? email;
  String? address;
  double balance; // Amount owed to supplier
  DateTime createdAt;

  Supplier({
    this.id,
    required this.name,
    this.company,
    this.phone,
    this.email,
    this.address,
    this.balance = 0.0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'company': company,
      'phone': phone,
      'email': email,
      'address': address,
      'balance': balance,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory Supplier.fromMap(Map<String, dynamic> map) {
    return Supplier(
      id: map['id'],
      name: map['name'] ?? '',
      company: map['company'],
      phone: map['phone'],
      email: map['email'],
      address: map['address'],
      balance: (map['balance'] as num?)?.toDouble() ?? 0.0,
      createdAt: map['created_at'] != null ? DateTime.parse(map['created_at']) : DateTime.now(),
    );
  }
}
