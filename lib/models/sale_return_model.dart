import 'dart:convert';
import 'cart_item_model.dart';
import 'sale_model.dart';

enum ReturnedCogsSource {
  persistedSnapshot,
  verifiedItemsJson,
  unknownLegacy,
}

class ReturnedCogsResolution {
  final double? value;
  final ReturnedCogsSource source;

  const ReturnedCogsResolution({required this.value, required this.source});

  bool get isKnown => value != null;
}

class SaleReturn {
  int? id;
  int saleId;
  String invoiceNo;
  String customerName;
  double totalRefund;

  /// Actual customer receivable reduction recorded on this return.
  /// `null` strictly indicates a legacy pre-v9 return where balance deduction
  /// was never recorded; v9+ returns always persist an explicit non-null value
  /// (including `0.0`).
  double? balanceDeducted;

  /// Historical COGS snapshot for the returned items computed from the original
  /// sale's item cost snapshots. `null` indicates unknown or unavailable
  /// historical cost data.
  double? returnedCogs;

  DateTime returnDate;
  String? reason;
  String? itemsJson;

  SaleReturn({
    this.id,
    required this.saleId,
    required this.invoiceNo,
    required this.customerName,
    required this.totalRefund,
    this.balanceDeducted,
    this.returnedCogs,
    DateTime? returnDate,
    this.reason,
    this.itemsJson,
  }) : returnDate = returnDate ?? DateTime.now();

  List<CartItem> get returnedItems => CartItem.decodeList(itemsJson);

  bool get hasKnownBalanceDeduction => balanceDeducted != null;

  bool get hasKnownReturnedCogs =>
      returnedCogs != null && returnedCogs!.isFinite && returnedCogs! >= 0.0;

  /// Combined economic reversal (cash refunded + receivable deducted) when
  /// [balanceDeducted] is explicitly recorded; `null` for legacy unknown rows.
  double? get totalReversedRevenue =>
      balanceDeducted != null ? (totalRefund + balanceDeducted!) : null;

  /// Resolves returned COGS without silently treating missing/invalid legacy
  /// buying-price snapshots as `0.0`.
  ///
  /// - Explicit non-null [returnedCogs] is authoritative (`persistedSnapshot`).
  /// - For v9+ return records (`balanceDeducted != null`), a `null`
  ///   [returnedCogs] means historical cost was already determined to be
  ///   unavailable at return time and must remain unknown without falling back
  ///   to `items_json`.
  /// - Only pre-v9 legacy records (`balanceDeducted == null`) fall back to
  ///   verified `items_json` buying-price snapshots.
  ReturnedCogsResolution resolveReturnedCogs({Sale? originalSale}) {
    if (returnedCogs != null &&
        returnedCogs!.isFinite &&
        returnedCogs! >= 0.0) {
      return ReturnedCogsResolution(
        value: returnedCogs!,
        source: ReturnedCogsSource.persistedSnapshot,
      );
    }

    if (balanceDeducted != null) {
      return const ReturnedCogsResolution(
        value: null,
        source: ReturnedCogsSource.unknownLegacy,
      );
    }

    final raw = itemsJson;
    if (raw == null || raw.trim().isEmpty) {
      return const ReturnedCogsResolution(
        value: null,
        source: ReturnedCogsSource.unknownLegacy,
      );
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List || decoded.isEmpty) {
        return const ReturnedCogsResolution(
          value: null,
          source: ReturnedCogsSource.unknownLegacy,
        );
      }

      final Map<String, double> origCostByKey = {};
      if (originalSale != null) {
        final origItems = originalSale.cartItems;
        if (origItems.isNotEmpty) {
          for (final it in origItems) {
            final key = '${it.productId}:${it.variantId ?? 0}';
            origCostByKey[key] = it.buyingPrice;
          }
        } else if (originalSale.productId > 0) {
          origCostByKey['${originalSale.productId}:0'] =
              originalSale.buyingPrice;
        }
      }

      double totalCogs = 0.0;
      for (final entry in decoded) {
        if (entry is! Map) {
          return const ReturnedCogsResolution(
            value: null,
            source: ReturnedCogsSource.unknownLegacy,
          );
        }
        final map = Map<String, dynamic>.from(entry);
        final rawQty = map['quantity'];
        final rawCost = map['buying_price'];
        if (rawQty is! num || rawQty <= 0) {
          return const ReturnedCogsResolution(
            value: null,
            source: ReturnedCogsSource.unknownLegacy,
          );
        }
        if (!map.containsKey('buying_price') || rawCost is! num) {
          return const ReturnedCogsResolution(
            value: null,
            source: ReturnedCogsSource.unknownLegacy,
          );
        }
        final cost = rawCost.toDouble();
        if (cost.isNaN || cost.isInfinite || cost < 0.0) {
          return const ReturnedCogsResolution(
            value: null,
            source: ReturnedCogsSource.unknownLegacy,
          );
        }

        // Guard against legacy 0.0 placeholder when original sale had positive cost
        if (cost == 0.0 && origCostByKey.isNotEmpty) {
          final pid = (map['product_id'] as num?)?.toInt() ?? 0;
          final vid = (map['variant_id'] as num?)?.toInt() ?? 0;
          final origCost = origCostByKey['$pid:$vid'];
          if (origCost != null && origCost > 0.0) {
            return const ReturnedCogsResolution(
              value: null,
              source: ReturnedCogsSource.unknownLegacy,
            );
          }
        }

        totalCogs += cost * rawQty.toInt();
      }

      return ReturnedCogsResolution(
        value: totalCogs,
        source: ReturnedCogsSource.verifiedItemsJson,
      );
    } catch (_) {
      return const ReturnedCogsResolution(
        value: null,
        source: ReturnedCogsSource.unknownLegacy,
      );
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'sale_id': saleId,
      'invoice_no': invoiceNo,
      'customer_name': customerName,
      'total_refund': totalRefund,
      'balance_deducted': balanceDeducted,
      'returned_cogs': returnedCogs,
      'return_date': returnDate.toIso8601String(),
      'reason': reason,
      'items_json': itemsJson,
    };
  }

  factory SaleReturn.fromMap(Map<String, dynamic> map) {
    return SaleReturn(
      id: map['id'],
      saleId: (map['sale_id'] as num?)?.toInt() ?? 0,
      invoiceNo: map['invoice_no'] ?? '',
      customerName: map['customer_name'] ?? 'Walk-in Customer',
      totalRefund: (map['total_refund'] as num?)?.toDouble() ?? 0.0,
      balanceDeducted: (map['balance_deducted'] as num?)?.toDouble(),
      returnedCogs: (map['returned_cogs'] as num?)?.toDouble(),
      returnDate: map['return_date'] != null
          ? DateTime.parse(map['return_date'])
          : DateTime.now(),
      reason: map['reason'],
      itemsJson: map['items_json'],
    );
  }
}
