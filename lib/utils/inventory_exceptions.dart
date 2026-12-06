/// Shared typed exceptions for inventory stock validation and safe deletion.
class StockShortage {
  final int productId;
  final int? variantId;
  final String itemName;
  final int requestedQuantity;
  final int availableQuantity;
  final String unit;

  const StockShortage({
    required this.productId,
    this.variantId,
    required this.itemName,
    required this.requestedQuantity,
    required this.availableQuantity,
    this.unit = 'Pcs',
  });

  String describe() {
    if (availableQuantity <= 0) {
      return '"$itemName" is out of stock (requested $requestedQuantity $unit, available 0 $unit).';
    }
    return '"$itemName" has insufficient stock (requested $requestedQuantity $unit, available $availableQuantity $unit).';
  }
}

/// Thrown when live database stock cannot satisfy a requested sale or checkout.
class InsufficientStockException implements Exception {
  final List<StockShortage> shortages;

  const InsufficientStockException(this.shortages);

  String get message {
    if (shortages.isEmpty) {
      return 'Insufficient stock to complete checkout.';
    }
    if (shortages.length == 1) {
      return shortages.first.describe();
    }
    final summary = shortages.map((s) => s.describe()).join(' ');
    return 'Insufficient stock for ${shortages.length} items: $summary';
  }

  @override
  String toString() => message;
}

/// Thrown when deleting a product, variant, or supplier is blocked because
/// historical records or active balances still reference it.
class RecordInUseException implements Exception {
  final String entityType;
  final String entityName;
  final Map<String, int> referenceCounts;
  final String? customReason;

  const RecordInUseException({
    required this.entityType,
    required this.entityName,
    this.referenceCounts = const {},
    this.customReason,
  });

  String get message {
    if (customReason != null && customReason!.trim().isNotEmpty) {
      return customReason!.trim();
    }
    if (referenceCounts.isEmpty) {
      return '$entityType "$entityName" cannot be deleted because it is referenced by existing records.';
    }
    final parts = referenceCounts.entries
        .where((e) => e.value > 0)
        .map((e) => '${e.value} ${e.key}')
        .toList();
    if (parts.isEmpty) {
      return '$entityType "$entityName" cannot be deleted because it is referenced by existing records.';
    }
    return '$entityType "$entityName" cannot be deleted because it is referenced by ${parts.join(', ')}.';
  }

  @override
  String toString() => message;
}
