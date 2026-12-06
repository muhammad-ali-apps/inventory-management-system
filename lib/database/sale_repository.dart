import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/cart_item_model.dart';
import '../models/compatibility_models.dart';
import '../models/sale_model.dart';
import '../models/sale_return_model.dart';
import '../utils/inventory_exceptions.dart';
import 'customer_repository.dart';
import 'database_helper.dart';

/// Read-only summary of what remains returnable for a given sale invoice.
class SaleReturnSummary {
  final int saleId;
  final Map<String, int> remainingQtyByKey;

  /// Remaining returnable invoice value (`V_rem = max(0, T - (C_prior + B_prior))`).
  final double remainingRefundableAmount;

  /// Alias for [remainingRefundableAmount] (`V_rem`).
  double get remainingReturnableValue => remainingRefundableAmount;

  /// Remaining attributable invoice due (`D_rem = max(0, D - B_prior)`, `0` for walk-in).
  final double remainingAttributableDue;

  /// Remaining recorded paid amount eligible for cash refund (`C_max = P_rem = max(0, P - C_prior)`).
  final double remainingPaidRefundable;

  final bool isFullyReturned;
  final double priorRefundedTotal;
  final double priorBalanceDeducted;

  /// True when a customer-linked active sale has at least one legacy pre-v9
  /// return row whose `balance_deducted` is `NULL` (unknown).
  final bool hasUnknownLegacyBalanceDeduction;

  const SaleReturnSummary({
    required this.saleId,
    required this.remainingQtyByKey,
    required this.remainingRefundableAmount,
    this.remainingAttributableDue = 0.0,
    this.remainingPaidRefundable = 0.0,
    required this.isFullyReturned,
    required this.priorRefundedTotal,
    this.priorBalanceDeducted = 0.0,
    this.hasUnknownLegacyBalanceDeduction = false,
  });

  int remainingForItem(int productId, int? variantId) =>
      remainingQtyByKey['$productId:${variantId ?? 0}'] ?? 0;
}

class SaleRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final CustomerRepository _customerRepo = CustomerRepository();

  static const double _amountTolerance = 0.01;
  static const double _zeroEpsilon = 1e-9;

  String _itemKey(int productId, int? variantId) =>
      '$productId:${variantId ?? 0}';

  List<CartItem> _resolveSaleItems(Sale sale) {
    final decoded = sale.cartItems;
    if (decoded.isNotEmpty) return decoded;
    if (sale.productId > 0 && sale.quantity > 0) {
      return [
        CartItem(
          productId: sale.productId,
          productName: sale.productName,
          unitPrice: sale.unitPrice,
          buyingPrice: sale.buyingPrice,
          quantity: sale.quantity,
          maxStock: 0,
        ),
      ];
    }
    return const [];
  }

  /// Validates live database stock for [items] without mutating any records.
  ///
  /// Returns an empty list when all requested items/variants have sufficient
  /// live stock; otherwise returns all detected [StockShortage] entries.
  Future<List<StockShortage>> validateCartStockLive(
    List<CartItem> items, {
    bool requireVariantForVariantProducts = true,
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await dbHelper.database;
    return await _collectStockShortages(
      exec,
      items,
      requireVariantForVariantProducts: requireVariantForVariantProducts,
    );
  }

  Future<List<StockShortage>> _collectStockShortages(
    DatabaseExecutor exec,
    List<CartItem> items, {
    required bool requireVariantForVariantProducts,
  }) async {
    // Aggregate requested quantities per (productId, variantId) so duplicate
    // lines in a cart cannot bypass live stock checks.
    final requestedByKey = <String, int>{};
    final representativeItemByKey = <String, CartItem>{};
    final distinctProductIds = <int>{};

    for (final item in items) {
      if (item.productId <= 0) {
        throw ArgumentError('Sale item "${item.displayName}" has an invalid product id.');
      }
      if (item.quantity <= 0) {
        throw ArgumentError(
          'Sale quantity for "${item.displayName}" must be greater than 0.',
        );
      }
      final key = _itemKey(item.productId, item.variantId);
      requestedByKey[key] = (requestedByKey[key] ?? 0) + item.quantity;
      representativeItemByKey.putIfAbsent(key, () => item);
      distinctProductIds.add(item.productId);
    }

    final productRowById = <int, Map<String, Object?>>{};
    final variantsByProductId = <int, Map<int, SellableProductVariant>>{};

    for (final pid in distinctProductIds) {
      final pRows = await exec.query(
        'products',
        columns: ['id', 'name', 'unit', 'current_quantity'],
        where: 'id = ?',
        whereArgs: [pid],
        limit: 1,
      );
      if (pRows.isEmpty) {
        throw StateError('Product id $pid does not exist.');
      }
      productRowById[pid] = pRows.first;

      final vRows = await exec.query(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [pid],
        orderBy: 'id ASC',
      );
      final map = <int, SellableProductVariant>{};
      for (final row in vRows) {
        final v = SellableProductVariant.fromMap(row);
        if (v.id != null) {
          map[v.id!] = v;
        }
      }
      variantsByProductId[pid] = map;
    }

    final shortages = <StockShortage>[];

    for (final entry in requestedByKey.entries) {
      final item = representativeItemByKey[entry.key]!;
      final requestedQty = entry.value;
      final productRow = productRowById[item.productId]!;
      final productName = (productRow['name'] ?? item.productName).toString();
      final unit = (productRow['unit'] ?? item.unit).toString();
      final liveParentQty =
          (productRow['current_quantity'] as num?)?.toInt() ?? 0;
      final productVariants = variantsByProductId[item.productId]!;

      if (productVariants.isNotEmpty) {
        if (item.variantId == null) {
          if (requireVariantForVariantProducts) {
            throw ArgumentError(
              'A product variant must be selected for "$productName".',
            );
          }
          // Legacy caller fallback (no variantId supplied): still prevent
          // overselling against live parent quantity.
          if (liveParentQty < requestedQty) {
            shortages.add(
              StockShortage(
                productId: item.productId,
                itemName: productName,
                requestedQuantity: requestedQty,
                availableQuantity: liveParentQty,
                unit: unit,
              ),
            );
          }
          continue;
        }

        final matchedVariant = productVariants[item.variantId!];
        if (matchedVariant == null) {
          throw StateError(
            'Variant id ${item.variantId} does not belong to product "$productName".',
          );
        }

        if (matchedVariant.stockQuantity < requestedQty) {
          shortages.add(
            StockShortage(
              productId: item.productId,
              variantId: matchedVariant.id,
              itemName: '$productName (${matchedVariant.displaySummary})',
              requestedQuantity: requestedQty,
              availableQuantity: matchedVariant.stockQuantity,
              unit: unit,
            ),
          );
        }
      } else {
        if (item.variantId != null) {
          throw StateError(
            'Variant id ${item.variantId} does not exist for product "$productName".',
          );
        }
        if (liveParentQty < requestedQty) {
          shortages.add(
            StockShortage(
              productId: item.productId,
              itemName: productName,
              requestedQuantity: requestedQty,
              availableQuantity: liveParentQty,
              unit: unit,
            ),
          );
        }
      }
    }

    return shortages;
  }

  /// Adds a sale (single or POS multi-item) atomically with live database
  /// stock validation before writing any sale, balance, or stock changes.
  Future<int> addSale(
    Sale sale, {
    bool requireVariantForVariantProducts = false,
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return await _addSaleWithExecutor(
        executor,
        sale,
        requireVariantForVariantProducts: requireVariantForVariantProducts,
      );
    }
    final Database db = await dbHelper.database;
    return await db.transaction(
      (txn) => _addSaleWithExecutor(
        txn,
        sale,
        requireVariantForVariantProducts: requireVariantForVariantProducts,
      ),
    );
  }

  Future<int> _addSaleWithExecutor(
    DatabaseExecutor txn,
    Sale sale, {
    required bool requireVariantForVariantProducts,
  }) async {
    if (sale.totalAmount.isNaN ||
        sale.totalAmount.isInfinite ||
        sale.totalAmount < 0) {
      throw ArgumentError('Sale total amount cannot be negative.');
    }
    if (sale.paidAmount.isNaN ||
        sale.paidAmount.isInfinite ||
        sale.paidAmount < 0) {
      throw ArgumentError('Paid amount cannot be negative.');
    }
    if (sale.dueAmount.isNaN ||
        sale.dueAmount.isInfinite ||
        sale.dueAmount < 0) {
      throw ArgumentError('Due amount cannot be negative.');
    }
    if (sale.paidAmount > sale.totalAmount + _amountTolerance) {
      throw ArgumentError('Paid amount cannot exceed sale total.');
    }

    final items = _resolveSaleItems(sale);
    if (items.isEmpty) {
      throw ArgumentError('Sale must include at least one item.');
    }

    // Verify customer exists when supplied
    if (sale.customerId != null) {
      final customerRows = await txn.query(
        'customers',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [sale.customerId],
        limit: 1,
      );
      if (customerRows.isEmpty) {
        throw StateError('Customer id ${sale.customerId} does not exist.');
      }
    }

    // 1. Live database stock validation inside transaction BEFORE any writes
    final shortages = await _collectStockShortages(
      txn,
      items,
      requireVariantForVariantProducts: requireVariantForVariantProducts,
    );
    if (shortages.isNotEmpty) {
      throw InsufficientStockException(shortages);
    }

    final nowIso = DateTime.now().toIso8601String();

    // 2. Insert sale record (preserving exact cost/price/profit snapshots)
    final id = await txn.insert('sales', sale.toMap());

    // 3. Adjust customer balance & spend when linked to a customer
    if (sale.customerId != null) {
      await _customerRepo.adjustCustomerBalance(
        sale.customerId!,
        sale.dueAmount,
        sale.totalAmount,
        executor: txn,
      );
    }

    // 4. Deduct live stock atomically for every item/variant
    for (final item in items) {
      if (item.variantId != null) {
        final variantUpdated = await txn.rawUpdate(
          '''
          UPDATE product_variants
          SET stock_quantity = stock_quantity - ?
          WHERE id = ? AND product_id = ?
        ''',
          [item.quantity, item.variantId, item.productId],
        );
        if (variantUpdated != 1) {
          throw StateError(
            'Failed to deduct stock for variant id ${item.variantId}.',
          );
        }

        // Keep parent aggregate stock synchronized by exact delta while
        // avoiding introducing negative parent stock on pre-drifted rows.
        final parentUpdated = await txn.rawUpdate(
          '''
          UPDATE products
          SET current_quantity = MAX(0, current_quantity - ?),
              updated_at = ?
          WHERE id = ?
        ''',
          [item.quantity, nowIso, item.productId],
        );
        if (parentUpdated != 1) {
          throw StateError(
            'Failed to deduct parent stock for product id ${item.productId}.',
          );
        }
      } else {
        final parentUpdated = await txn.rawUpdate(
          '''
          UPDATE products
          SET current_quantity = current_quantity - ?,
              updated_at = ?
          WHERE id = ?
        ''',
          [item.quantity, nowIso, item.productId],
        );
        if (parentUpdated != 1) {
          throw StateError(
            'Failed to deduct stock for product id ${item.productId}.',
          );
        }
      }
    }

    return id;
  }

  /// Extracts verified historical unit cost snapshots per `(productId:variantId)`
  /// directly from the raw `sales` row / `sales.items_json` without silently
  /// coercing missing JSON `buying_price` keys to `0.0`.
  ///
  /// Returns `null` for any key whose historical cost snapshot is missing,
  /// non-numeric, or negative.
  Map<String, double?> _extractOriginalUnitCostSnapshots(
    Map<String, Object?> rawSaleRow,
    Sale originalSale,
  ) {
    final result = <String, double?>{};
    final rawJson = originalSale.itemsJson;
    if (rawJson != null && rawJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is List && decoded.isNotEmpty) {
          for (final entry in decoded) {
            if (entry is! Map) continue;
            final map = Map<String, dynamic>.from(entry);
            final pid = (map['product_id'] as num?)?.toInt() ?? 0;
            final vid = (map['variant_id'] as num?)?.toInt();
            final key = _itemKey(pid, vid);
            if (!map.containsKey('buying_price') ||
                map['buying_price'] is! num) {
              result[key] = null;
              continue;
            }
            final cost = (map['buying_price'] as num).toDouble();
            if (cost.isNaN || cost.isInfinite || cost < 0.0) {
              result[key] = null;
            } else {
              result[key] = cost;
            }
          }
          return result;
        }
      } catch (_) {
        // Fall through to raw sale row fallback
      }
    }

    if (originalSale.productId > 0) {
      final rawCost = rawSaleRow['buying_price'];
      final key = _itemKey(originalSale.productId, null);
      if (rawCost is num) {
        final cost = rawCost.toDouble();
        result[key] = (cost.isNaN || cost.isInfinite || cost < 0.0)
            ? null
            : cost;
      } else {
        result[key] = null;
      }
    }
    return result;
  }

  /// Computes remaining returnable quantities per `(productId, variantId)` and
  /// cumulative remaining returnable value (`V_rem`), attributable due (`D_rem`),
  /// and cash refund ceiling (`P_rem`, Policy 1) for an existing sale.
  Future<SaleReturnSummary> getSaleReturnSummary(
    int saleId, {
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await dbHelper.database;
    final saleRows = await exec.query(
      'sales',
      where: 'id = ?',
      whereArgs: [saleId],
      limit: 1,
    );
    if (saleRows.isEmpty) {
      throw StateError('Original sale id $saleId not found.');
    }
    final originalSale = Sale.fromMap(saleRows.first);
    final originalItems = _resolveSaleItems(originalSale);

    final priorRows = await exec.query(
      'sale_returns',
      where: 'sale_id = ?',
      whereArgs: [saleId],
    );
    final priorReturns = priorRows.map(SaleReturn.fromMap).toList();

    final originalQtyByKey = <String, int>{};
    for (final orig in originalItems) {
      final key = _itemKey(orig.productId, orig.variantId);
      originalQtyByKey[key] = (originalQtyByKey[key] ?? 0) + orig.quantity;
    }

    final priorQtyByKey = <String, int>{};
    double priorRefunded = 0.0;
    double priorBalanceDeducted = 0.0;
    bool hasUnknownLegacyBalanceDeduction = false;
    bool legacyFullReturnExists = false;

    for (final prior in priorReturns) {
      priorRefunded += prior.totalRefund;
      if (prior.balanceDeducted != null) {
        priorBalanceDeducted += prior.balanceDeducted!;
      } else if (originalSale.customerId != null) {
        hasUnknownLegacyBalanceDeduction = true;
      }
      final priorItems = prior.returnedItems;
      if (priorItems.isNotEmpty) {
        for (final pi in priorItems) {
          final key = _itemKey(pi.productId, pi.variantId);
          priorQtyByKey[key] = (priorQtyByKey[key] ?? 0) + pi.quantity;
        }
      } else if (originalSale.isReturned == 1 ||
          originalSale.totalAmount <= 0 ||
          prior.totalRefund >= originalSale.totalAmount - _amountTolerance) {
        legacyFullReturnExists = true;
      }
    }

    if (legacyFullReturnExists ||
        (originalSale.isReturned == 1 && priorReturns.isEmpty)) {
      return SaleReturnSummary(
        saleId: saleId,
        remainingQtyByKey: {for (final k in originalQtyByKey.keys) k: 0},
        remainingRefundableAmount: 0.0,
        remainingAttributableDue: 0.0,
        remainingPaidRefundable: 0.0,
        isFullyReturned: true,
        priorRefundedTotal: priorRefunded,
        priorBalanceDeducted: priorBalanceDeducted,
        hasUnknownLegacyBalanceDeduction: hasUnknownLegacyBalanceDeduction,
      );
    }

    final remainingByKey = <String, int>{};
    bool allZero = originalQtyByKey.isNotEmpty;
    for (final entry in originalQtyByKey.entries) {
      final rem = entry.value - (priorQtyByKey[entry.key] ?? 0);
      final safeRem = rem > 0 ? rem : 0;
      remainingByKey[entry.key] = safeRem;
      if (safeRem > 0) allZero = false;
    }

    final double rawVRem =
        originalSale.totalAmount - (priorRefunded + priorBalanceDeducted);
    final double vRem = rawVRem > 0.009 ? rawVRem : 0.0;

    final double rawDRem = originalSale.customerId == null
        ? 0.0
        : (originalSale.dueAmount - priorBalanceDeducted);
    final double dRem = rawDRem > 0.009 ? rawDRem : 0.0;

    final double rawPRem = originalSale.paidAmount - priorRefunded;
    final double pRem = rawPRem > 0.009 ? rawPRem : 0.0;

    return SaleReturnSummary(
      saleId: saleId,
      remainingQtyByKey: remainingByKey,
      remainingRefundableAmount: vRem,
      remainingAttributableDue: dRem,
      remainingPaidRefundable: pRem,
      isFullyReturned: allZero,
      priorRefundedTotal: priorRefunded,
      priorBalanceDeducted: priorBalanceDeducted,
      hasUnknownLegacyBalanceDeduction: hasUnknownLegacyBalanceDeduction,
    );
  }

  /// Records a full or partial Sale Return & Refund atomically:
  /// - Validates original sale existence, item membership, and remaining
  ///   returnable quantities (preventing duplicate and excessive returns).
  /// - Enforces Policy 1 cash refund ceiling (`totalRefund <= P_rem`),
  ///   cumulative attributable due limit (`balanceDeduct <= D_rem`), live
  ///   customer balance validation (no silent flooring), and combined economic
  ///   reversal limit (`totalRefund + balanceDeduct <= V_rem + 0.01`).
  /// - Computes and persists `returned_cogs` strictly from original sale
  ///   item cost snapshots (preserving `null` when historical cost is missing).
  /// - Restocks exact product/variant quantities without altering historical
  ///   sale cost or profit snapshots.
  /// - Marks `sales.is_returned = 1` once all original quantities are returned.
  Future<int> addSaleReturn(
    SaleReturn ret,
    List<CartItem> itemsToRestock, {
    double? customerBalanceDeduct,
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return await _addSaleReturnWithExecutor(
        executor,
        ret,
        itemsToRestock,
        customerBalanceDeduct: customerBalanceDeduct,
      );
    }
    final Database db = await dbHelper.database;
    return await db.transaction(
      (txn) => _addSaleReturnWithExecutor(
        txn,
        ret,
        itemsToRestock,
        customerBalanceDeduct: customerBalanceDeduct,
      ),
    );
  }

  Future<int> _addSaleReturnWithExecutor(
    DatabaseExecutor txn,
    SaleReturn ret,
    List<CartItem> itemsToRestock, {
    double? customerBalanceDeduct,
  }) async {
    if (itemsToRestock.isEmpty) {
      throw ArgumentError('Sale return must include at least one item.');
    }
    if (ret.totalRefund.isNaN ||
        ret.totalRefund.isInfinite ||
        ret.totalRefund < 0) {
      throw ArgumentError('Return refund amount cannot be negative.');
    }
    final double requestedRefund =
        ret.totalRefund <= _zeroEpsilon ? 0.0 : ret.totalRefund;
    final double rawBalanceDeduct =
        customerBalanceDeduct ?? ret.balanceDeducted ?? 0.0;
    if (rawBalanceDeduct.isNaN ||
        rawBalanceDeduct.isInfinite ||
        rawBalanceDeduct < 0) {
      throw ArgumentError('Customer balance deduction cannot be negative.');
    }
    final double requestedBalanceDeduct =
        rawBalanceDeduct <= _zeroEpsilon ? 0.0 : rawBalanceDeduct;

    for (final item in itemsToRestock) {
      if (item.quantity <= 0) {
        throw ArgumentError(
          'Return quantity for "${item.displayName}" must be greater than 0.',
        );
      }
    }

    final saleRows = await txn.query(
      'sales',
      where: 'id = ?',
      whereArgs: [ret.saleId],
      limit: 1,
    );
    if (saleRows.isEmpty) {
      throw StateError('Original sale id ${ret.saleId} not found.');
    }
    final rawSaleRow = saleRows.first;
    final originalSale = Sale.fromMap(rawSaleRow);
    final summary = await getSaleReturnSummary(ret.saleId, executor: txn);

    if (summary.isFullyReturned) {
      throw StateError('This sale has already been fully returned.');
    }

    // 1. Validate customer balance eligibility & legacy ambiguity (strict: any
    //    positive monetary amount > _zeroEpsilon is rejected, not <= 0.01)
    if (originalSale.customerId == null &&
        requestedBalanceDeduct > _zeroEpsilon) {
      throw ArgumentError(
        'Walk-in sales have no customer balance to deduct.',
      );
    }
    if (summary.hasUnknownLegacyBalanceDeduction &&
        requestedBalanceDeduct > _zeroEpsilon) {
      throw StateError(
        'Cannot automatically deduct customer balance because a legacy return '
        'on this invoice has an unrecorded balance deduction.',
      );
    }

    // 2. Enforce Policy 1 cash refund ceiling (`C_max = P_rem`), attributable
    //    due ceiling (`D_rem`), and combined economic limit (`V_rem`).
    //    Zero ceilings reject any positive request (> _zeroEpsilon); positive
    //    ceilings allow <= _amountTolerance (0.01) rounding and clamp to the
    //    exact ceiling so persisted return amounts match applied ledger deltas.
    if (requestedRefund > _zeroEpsilon &&
        (summary.remainingPaidRefundable <= _zeroEpsilon ||
            requestedRefund >
                summary.remainingPaidRefundable + _amountTolerance)) {
      throw ArgumentError(
        'Cash refund (${requestedRefund.toStringAsFixed(2)}) exceeds the '
        'remaining recorded paid amount (${summary.remainingPaidRefundable.toStringAsFixed(2)}) for this invoice.',
      );
    }
    if (requestedBalanceDeduct > _zeroEpsilon &&
        (summary.remainingAttributableDue <= _zeroEpsilon ||
            requestedBalanceDeduct >
                summary.remainingAttributableDue + _amountTolerance)) {
      throw ArgumentError(
        'Balance deduction (${requestedBalanceDeduct.toStringAsFixed(2)}) '
        'exceeds the remaining attributable due (${summary.remainingAttributableDue.toStringAsFixed(2)}) for this invoice.',
      );
    }
    final double requestedCombined = requestedRefund + requestedBalanceDeduct;
    if (originalSale.totalAmount > 0 &&
        requestedCombined > _zeroEpsilon &&
        (summary.remainingReturnableValue <= _zeroEpsilon ||
            requestedCombined >
                summary.remainingReturnableValue + _amountTolerance)) {
      throw ArgumentError(
        'Combined cash refund and balance deduction (${requestedCombined.toStringAsFixed(2)}) '
        'exceeds the remaining returnable value (${summary.remainingReturnableValue.toStringAsFixed(2)}) for this invoice.',
      );
    }

    double appliedRefund = requestedRefund > summary.remainingPaidRefundable
        ? summary.remainingPaidRefundable
        : requestedRefund;
    double appliedBalanceDeduct =
        requestedBalanceDeduct > summary.remainingAttributableDue
        ? summary.remainingAttributableDue
        : requestedBalanceDeduct;

    // 3. Validate live customer aggregate balance BEFORE any stock/table writes
    //    and clamp within-tolerance deduction to liveBalance so persisted
    //    balance_deducted equals the exact customer balance reduction.
    if (originalSale.customerId != null &&
        appliedBalanceDeduct > _zeroEpsilon) {
      final custRows = await txn.query(
        'customers',
        columns: ['id', 'name', 'outstanding_balance'],
        where: 'id = ?',
        whereArgs: [originalSale.customerId],
        limit: 1,
      );
      if (custRows.isEmpty) {
        throw StateError('Customer id ${originalSale.customerId} not found.');
      }
      final liveBalance =
          (custRows.first['outstanding_balance'] as num?)?.toDouble() ?? 0.0;
      if (liveBalance <= _zeroEpsilon ||
          appliedBalanceDeduct > liveBalance + _amountTolerance) {
        throw StateError(
          'Cannot deduct ${appliedBalanceDeduct.toStringAsFixed(2)} from customer '
          'balance: live outstanding balance is only ${liveBalance.toStringAsFixed(2)}.',
        );
      }
      if (appliedBalanceDeduct > liveBalance) {
        appliedBalanceDeduct = liveBalance;
      }
    }

    // Ensure clamped sum never exceeds remainingReturnableValue (`V_rem`)
    if (originalSale.totalAmount > 0 &&
        appliedRefund + appliedBalanceDeduct >
            summary.remainingReturnableValue) {
      final double excess =
          (appliedRefund + appliedBalanceDeduct) -
          summary.remainingReturnableValue;
      if (appliedBalanceDeduct >= excess) {
        appliedBalanceDeduct -= excess;
      } else {
        final double remainingExcess = excess - appliedBalanceDeduct;
        appliedBalanceDeduct = 0.0;
        appliedRefund = (appliedRefund - remainingExcess)
            .clamp(0.0, summary.remainingPaidRefundable)
            .toDouble();
      }
    }
    if (appliedRefund <= _zeroEpsilon) appliedRefund = 0.0;
    if (appliedBalanceDeduct <= _zeroEpsilon) appliedBalanceDeduct = 0.0;
    final double combinedReversal = appliedRefund + appliedBalanceDeduct;

    // 4. Aggregate & validate requested return quantities per (productId, variantId)
    final requestedQtyByKey = <String, int>{};
    final representativeByKey = <String, CartItem>{};
    for (final item in itemsToRestock) {
      final key = _itemKey(item.productId, item.variantId);
      requestedQtyByKey[key] = (requestedQtyByKey[key] ?? 0) + item.quantity;
      representativeByKey.putIfAbsent(key, () => item);
    }

    for (final entry in requestedQtyByKey.entries) {
      final item = representativeByKey[entry.key]!;
      if (!summary.remainingQtyByKey.containsKey(entry.key)) {
        throw ArgumentError(
          'Item "${item.displayName}" was not part of the original sale.',
        );
      }
      final remainingQty = summary.remainingQtyByKey[entry.key] ?? 0;
      if (remainingQty <= 0) {
        throw StateError(
          'Item "${item.displayName}" has already been fully returned.',
        );
      }
      if (entry.value > remainingQty) {
        throw ArgumentError(
          'Return quantity (${entry.value}) exceeds remaining returnable quantity ($remainingQty) for "${item.displayName}".',
        );
      }
    }

    // 5. Compute returned COGS strictly from original sale historical cost snapshots
    final origCostByKey = _extractOriginalUnitCostSnapshots(
      rawSaleRow,
      originalSale,
    );
    double? computedReturnedCogs = 0.0;
    for (final item in itemsToRestock) {
      final key = _itemKey(item.productId, item.variantId);
      final origUnitCost = origCostByKey[key];
      if (origUnitCost == null) {
        computedReturnedCogs = null;
        break;
      }
      computedReturnedCogs =
          computedReturnedCogs! + (origUnitCost * item.quantity);
    }

    // Determine whether this return completes returning all items on the sale
    bool allItemsNowReturned = summary.remainingQtyByKey.isNotEmpty;
    for (final entry in summary.remainingQtyByKey.entries) {
      final afterRemaining = entry.value - (requestedQtyByKey[entry.key] ?? 0);
      if (afterRemaining > 0) {
        allItemsNowReturned = false;
        break;
      }
    }

    final nowIso = DateTime.now().toIso8601String();
    final normalizedReturnedItemMaps = <Map<String, dynamic>>[];

    // 6. Restock products and exact variants back into inventory
    for (final item in itemsToRestock) {
      final productRows = await txn.query(
        'products',
        columns: ['id', 'name', 'sku'],
        where: 'id = ?',
        whereArgs: [item.productId],
        limit: 1,
      );
      if (productRows.isEmpty) {
        throw StateError('Product id ${item.productId} does not exist.');
      }
      final dbProductName =
          (productRows.first['name'] ?? item.productName).toString();

      if (item.variantId != null) {
        final variantUpdated = await txn.rawUpdate(
          '''
          UPDATE product_variants
          SET stock_quantity = stock_quantity + ?
          WHERE id = ? AND product_id = ?
        ''',
          [item.quantity, item.variantId, item.productId],
        );
        if (variantUpdated != 1) {
          throw StateError(
            'Variant id ${item.variantId} does not belong to product "$dbProductName".',
          );
        }
      }

      final parentUpdated = await txn.rawUpdate(
        '''
        UPDATE products
        SET current_quantity = current_quantity + ?,
            updated_at = ?
        WHERE id = ?
      ''',
        [item.quantity, nowIso, item.productId],
      );
      if (parentUpdated != 1) {
        throw StateError(
          'Failed to restock product id ${item.productId}.',
        );
      }

      final key = _itemKey(item.productId, item.variantId);
      final origUnitCost = origCostByKey[key];
      final normalizedItem = item.copyWith(
        productName: item.productName.trim().isNotEmpty
            ? item.productName.trim()
            : dbProductName,
        buyingPrice: origUnitCost ?? 0.0,
      );
      final itemMap = normalizedItem.toMap();
      if (origUnitCost == null) {
        // Omit unverified cost/profit keys so unknown original cost is never
        // persisted as a misleading verified 0.0 snapshot in items_json.
        itemMap.remove('buying_price');
        itemMap.remove('profit');
      }
      normalizedReturnedItemMaps.add(itemMap);
    }

    // 7. Persist sale_returns record with exact clamped refund, balance_deducted, and returned_cogs
    ret.totalRefund = appliedRefund;
    ret.balanceDeducted = appliedBalanceDeduct;
    ret.returnedCogs = computedReturnedCogs;
    ret.itemsJson = jsonEncode(normalizedReturnedItemMaps);
    final id = await txn.insert('sale_returns', ret.toMap());

    // 8. Mark sale as returned once all original quantities are returned
    if (allItemsNowReturned) {
      await txn.rawUpdate('UPDATE sales SET is_returned = 1 WHERE id = ?', [
        ret.saleId,
      ]);
    }

    // 9. Update customer ledger strictly without silent flooring
    if (originalSale.customerId != null && combinedReversal > 0) {
      await _customerRepo.applyStrictBalanceDeduction(
        customerId: originalSale.customerId!,
        balanceDeduct: appliedBalanceDeduct,
        spentDeduct: combinedReversal,
        tolerance: _amountTolerance,
        executor: txn,
      );
    }

    return id;
  }

  /// Records a payment against an existing unpaid or partially paid invoice,
  /// accounting for previous partial-return balance deductions so an invoice
  /// can never be over-collected or paid after its attributable due is cleared.
  Future<void> recordInvoicePayment({
    required Sale sale,
    required double amount,
    required String paymentMethod,
    String? notes,
  }) async {
    if (sale.id == null) return;
    if (amount.isNaN || amount.isInfinite || amount <= 0) {
      throw ArgumentError('Payment amount must be greater than 0.');
    }

    final Database db = await dbHelper.database;
    final nowIso = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query(
        'sales',
        where: 'id = ?',
        whereArgs: [sale.id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Invoice id ${sale.id} not found.');
      }

      final current = Sale.fromMap(rows.first);
      if (current.isReturned == 1) {
        throw StateError('Cannot record payment against a returned invoice.');
      }

      final priorRows = await txn.query(
        'sale_returns',
        where: 'sale_id = ?',
        whereArgs: [sale.id],
      );
      final priorReturns = priorRows.map(SaleReturn.fromMap).toList();
      if (current.customerId != null &&
          priorReturns.any((r) => r.balanceDeducted == null)) {
        throw StateError(
          'Cannot record automatic invoice payment because a legacy return on '
          'this invoice has an unrecorded balance deduction.',
        );
      }

      final double priorBalanceDeducted = priorReturns.fold<double>(
        0.0,
        (sum, r) => sum + (r.balanceDeducted ?? 0.0),
      );
      final double rawRemainingDue = current.dueAmount - priorBalanceDeducted;
      final double remainingAttributableDue =
          rawRemainingDue > 0.009 ? rawRemainingDue : 0.0;

      if (remainingAttributableDue <= 0) {
        throw StateError(
          'This invoice has no remaining attributable due to collect.',
        );
      }
      if (amount > remainingAttributableDue + _amountTolerance) {
        throw ArgumentError(
          'Payment amount (${amount.toStringAsFixed(2)}) exceeds remaining '
          'attributable due (${remainingAttributableDue.toStringAsFixed(2)}) for this invoice.',
        );
      }

      double applied = amount > remainingAttributableDue
          ? remainingAttributableDue
          : amount;

      if (current.customerId != null) {
        final custRows = await txn.query(
          'customers',
          columns: ['id', 'outstanding_balance'],
          where: 'id = ?',
          whereArgs: [current.customerId],
          limit: 1,
        );
        if (custRows.isEmpty) {
          throw StateError('Customer id ${current.customerId} not found.');
        }
        final liveBalance =
            (custRows.first['outstanding_balance'] as num?)?.toDouble() ?? 0.0;
        if (liveBalance <= _zeroEpsilon ||
            applied > liveBalance + _amountTolerance) {
          throw StateError(
            'Cannot collect ${applied.toStringAsFixed(2)} from customer '
            'balance: live outstanding balance is only ${liveBalance.toStringAsFixed(2)}.',
          );
        }
        if (applied > liveBalance) {
          applied = liveBalance;
        }
      }

      final double newPaid = current.paidAmount + applied;
      final double rawDue = current.dueAmount - applied;
      final double newDue = rawDue < 0.005 ? 0.0 : rawDue;
      final double remainingAfter = remainingAttributableDue - applied;
      final String newStatus = remainingAfter < 0.01 ? 'Paid' : 'Partial';

      if (current.customerId != null) {
        await _customerRepo.applyStrictBalanceDeduction(
          customerId: current.customerId!,
          balanceDeduct: applied,
          spentDeduct: 0.0,
          tolerance: _amountTolerance,
          executor: txn,
        );
      }

      await txn.update(
        'sales',
        {
          'paid_amount': newPaid,
          'due_amount': newDue,
          'payment_status': newStatus,
        },
        where: 'id = ?',
        whereArgs: [sale.id],
      );

      if (current.customerId != null) {
        final invoiceLabel =
            (current.invoiceNo != null && current.invoiceNo!.trim().isNotEmpty)
                ? current.invoiceNo!.trim()
                : 'INV-${current.id.toString().padLeft(5, '0')}';
        final trimmedNotes = notes?.trim() ?? '';
        final combinedNotes = trimmedNotes.isNotEmpty
            ? 'Invoice $invoiceLabel — $trimmedNotes'
            : 'Payment for Invoice $invoiceLabel';

        await txn.insert('customer_payments', {
          'customer_id': current.customerId,
          'amount': applied,
          'payment_method': paymentMethod,
          'payment_date': nowIso,
          'notes': combinedNotes,
          'created_at': nowIso,
        });
      }
    });
  }

  // Get all sales
  Future<List<Sale>> getAllSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sales',
      orderBy: 'sale_date DESC',
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get all sale returns
  Future<List<SaleReturn>> getAllSaleReturns() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sale_returns',
      orderBy: 'return_date DESC',
    );
    return maps.map((m) => SaleReturn.fromMap(m)).toList();
  }

  // Get sales by product
  Future<List<Sale>> getSalesByProduct(int productId) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'sales',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'sale_date DESC',
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get total profit
  Future<double> getTotalProfit() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT SUM(profit) as total FROM sales WHERE is_returned = 0',
    );

    double profit = (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
    return profit;
  }

  // Get product-wise profit
  Future<Map<String, double>> getProductWiseProfit() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        product_name,
        SUM(profit) as total_profit,
        SUM(quantity) as total_quantity,
        SUM(total_amount) as total_sales
      FROM sales 
      WHERE is_returned = 0
      GROUP BY product_name
      ORDER BY total_profit DESC
    ''');

    Map<String, double> productProfits = {};
    for (var row in result) {
      if (row['product_name'] != null) {
        productProfits[row['product_name'].toString()] =
            row['total_profit'] != null
                ? (row['total_profit'] as num).toDouble()
                : 0.0;
      }
    }

    return productProfits;
  }

  // Get customer-wise sales
  Future<List<Map<String, dynamic>>> getCustomerWiseSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        customer_name,
        COUNT(*) as total_purchases,
        SUM(total_amount) as total_spent,
        SUM(profit) as total_profit
      FROM sales 
      WHERE customer_name IS NOT NULL AND customer_name != ''
      GROUP BY customer_name
      ORDER BY total_spent DESC
    ''');

    return result;
  }

  // Get monthly sales
  Future<List<Sale>> getMonthlySales(int year, int month) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.rawQuery(
      '''
      SELECT * FROM sales 
      WHERE strftime('%Y', sale_date) = ? 
      AND strftime('%m', sale_date) = ?
      ORDER BY sale_date DESC
    ''',
      [year.toString(), month.toString().padLeft(2, '0')],
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get total sales amount
  Future<double> getTotalSales() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT SUM(total_amount) as total FROM sales WHERE is_returned = 0',
    );

    return (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
  }

  // Get monthly total sales
  Future<double> getMonthlyTotalSales(int year, int month) async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> result = await db.rawQuery(
      '''
      SELECT SUM(total_amount) as total 
      FROM sales 
      WHERE strftime('%Y', sale_date) = ? 
      AND strftime('%m', sale_date) = ?
      AND is_returned = 0
    ''',
      [year.toString(), month.toString().padLeft(2, '0')],
    );

    return (result.isNotEmpty && result.first['total'] != null)
        ? (result.first['total'] as num).toDouble()
        : 0.0;
  }

  // Get today's sales
  Future<List<Sale>> getTodaySales() async {
    Database db = await dbHelper.database;
    final now = DateTime.now();
    final todayStr = "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    List<Map<String, dynamic>> maps = await db.rawQuery(
      '''
      SELECT * FROM sales 
      WHERE DATE(sale_date) = ?
      ORDER BY sale_date DESC
    ''',
      [todayStr],
    );

    return List.generate(maps.length, (i) {
      return Sale.fromMap(maps[i]);
    });
  }

  // Get today's total sales & order count
  Future<Map<String, dynamic>> getTodaySalesStats() async {
    final todayList = await getTodaySales();
    double total = 0;
    double profit = 0;
    for (var s in todayList) {
      total += s.totalAmount;
      profit += s.profit;
    }
    return {
      'count': todayList.length,
      'total': total,
      'profit': profit,
    };
  }

  // Delete sale
  Future<int> deleteSale(int id) async {
    Database db = await dbHelper.database;
    return await db.delete('sales', where: 'id = ?', whereArgs: [id]);
  }

  // Get sales summary
  Future<Map<String, dynamic>> getSalesSummary() async {
    Database db = await dbHelper.database;

    List<Map<String, dynamic>> result = await db.rawQuery('''
      SELECT 
        COUNT(*) as total_sales,
        SUM(quantity) as total_items,
        SUM(total_amount) as total_revenue,
        SUM(profit) as total_profit,
        AVG(profit) as avg_profit
      FROM sales
      WHERE is_returned = 0
    ''');

    return result.isNotEmpty ? result.first : {};
  }
}
