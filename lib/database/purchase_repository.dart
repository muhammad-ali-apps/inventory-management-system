import 'package:sqflite/sqflite.dart';
import '../models/compatibility_models.dart';
import '../models/purchase_model.dart';
import '../utils/costing_utils.dart';
import 'database_helper.dart';
import 'supplier_repository.dart';

class PurchaseRepository {
  final DatabaseHelper dbHelper = DatabaseHelper();
  final SupplierRepository _supplierRepo = SupplierRepository();

  static const double _amountTolerance = 0.01;

  String _itemKey(int productId, int? variantId) =>
      '$productId:${variantId ?? 0}';

  /// Adds a purchase order and updates product/variant stock, Weighted Average
  /// Cost (WAC), and supplier payable balance atomically.
  ///
  /// When [executor] is supplied, executes inside the caller's existing
  /// transaction without opening a nested transaction.
  Future<int> addPurchase(
    Purchase purchase, {
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return await _addPurchaseWithExecutor(executor, purchase);
    }
    final Database db = await dbHelper.database;
    return await db.transaction(
      (txn) => _addPurchaseWithExecutor(txn, purchase),
    );
  }

  Future<int> _addPurchaseWithExecutor(
    DatabaseExecutor txn,
    Purchase purchase,
  ) async {
    if (purchase.items.isEmpty) {
      throw ArgumentError('Purchase must include at least one item.');
    }
    if (purchase.totalAmount.isNaN ||
        purchase.totalAmount.isInfinite ||
        purchase.totalAmount < 0) {
      throw ArgumentError('Purchase total amount cannot be negative.');
    }
    if (purchase.paidAmount.isNaN ||
        purchase.paidAmount.isInfinite ||
        purchase.paidAmount < 0) {
      throw ArgumentError('Paid amount cannot be negative.');
    }
    if (purchase.dueAmount.isNaN ||
        purchase.dueAmount.isInfinite ||
        purchase.dueAmount < 0) {
      throw ArgumentError('Due amount cannot be negative.');
    }
    if (purchase.paidAmount > purchase.totalAmount + _amountTolerance) {
      throw ArgumentError('Paid amount cannot exceed total purchase amount.');
    }

    // Verify supplier reference if supplied
    if (purchase.supplierId != null) {
      final supplierRows = await txn.query(
        'suppliers',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [purchase.supplierId],
        limit: 1,
      );
      if (supplierRows.isEmpty) {
        throw StateError(
          'Supplier id ${purchase.supplierId} does not exist.',
        );
      }
    }

    final nowIso = DateTime.now().toIso8601String();
    final normalizedItems = <PurchaseItem>[];

    // 1. Validate each item, compute WAC sequentially, and update stock + cost
    for (final item in purchase.items) {
      if (item.quantity <= 0) {
        throw ArgumentError(
          'Purchased quantity for "${item.productName}" must be greater than 0.',
        );
      }
      if (item.grossUnitCost.isNaN ||
          item.grossUnitCost.isInfinite ||
          item.grossUnitCost < 0) {
        throw ArgumentError(
          'Purchase unit cost for "${item.productName}" cannot be negative.',
        );
      }
      if (item.costPrice.isNaN ||
          item.costPrice.isInfinite ||
          item.costPrice < 0) {
        throw ArgumentError(
          'Net unit cost for "${item.productName}" cannot be negative.',
        );
      }
      if (item.discountAmount.isNaN ||
          item.discountAmount.isInfinite ||
          item.discountAmount < 0) {
        throw ArgumentError(
          'Discount for "${item.productName}" cannot be negative.',
        );
      }

      final double netUnitCost = CostingUtils.calculateNetPurchaseUnitCost(
        quantity: item.quantity,
        grossUnitCost: item.grossUnitCost,
        discountAmount: item.discountAmount,
      );
      final double lineSubtotal = netUnitCost * item.quantity;

      final productRows = await txn.query(
        'products',
        columns: ['id', 'name', 'sku', 'current_quantity', 'buying_price'],
        where: 'id = ?',
        whereArgs: [item.productId],
        limit: 1,
      );
      if (productRows.isEmpty) {
        throw StateError('Product id ${item.productId} does not exist.');
      }
      final productRow = productRows.first;
      final String dbProductName = (productRow['name'] ?? item.productName)
          .toString();
      final int oldParentQty =
          (productRow['current_quantity'] as num?)?.toInt() ?? 0;
      final double oldParentCost =
          (productRow['buying_price'] as num?)?.toDouble() ?? 0.0;

      final variantRows = await txn.query(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [item.productId],
        orderBy: 'id ASC',
      );

      if (variantRows.isNotEmpty) {
        // Product has sellable variants: require valid owned variantId
        if (item.variantId == null) {
          throw ArgumentError(
            'A product variant must be selected for "$dbProductName".',
          );
        }

        Map<String, Object?>? matchedRow;
        for (final row in variantRows) {
          if ((row['id'] as num?)?.toInt() == item.variantId) {
            matchedRow = row;
            break;
          }
        }
        if (matchedRow == null) {
          throw StateError(
            'Variant id ${item.variantId} does not belong to product id ${item.productId}.',
          );
        }

        final matchedVariant = SellableProductVariant.fromMap(matchedRow);
        final int oldVariantQty = matchedVariant.stockQuantity;
        final double oldVariantCost = matchedVariant.effectiveBuyingPrice(
          oldParentCost,
        );
        final double newVariantWac = CostingUtils.calculateWeightedAverageCost(
          existingQuantity: oldVariantQty,
          existingAverageCost: oldVariantCost,
          purchasedQuantity: item.quantity,
          purchaseUnitCost: netUnitCost,
        );
        final int newVariantQty = oldVariantQty + item.quantity;

        final variantUpdated = await txn.rawUpdate(
          '''
          UPDATE product_variants
          SET stock_quantity = ?,
              buying_price = ?
          WHERE id = ? AND product_id = ?
        ''',
          [newVariantQty, newVariantWac, item.variantId, item.productId],
        );
        if (variantUpdated != 1) {
          throw StateError(
            'Failed to update variant id ${item.variantId} for product id ${item.productId}.',
          );
        }

        // Keep parent stock consistent via delta without touching parent
        // buying_price or overwriting unrelated legacy stock.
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
            'Failed to update parent stock for product id ${item.productId}.',
          );
        }

        normalizedItems.add(
          item.copyWith(
            productName: item.productName.trim().isNotEmpty
                ? item.productName.trim()
                : dbProductName,
            variantLabel:
                (item.variantLabel != null &&
                    item.variantLabel!.trim().isNotEmpty)
                ? item.variantLabel!.trim()
                : matchedVariant.displaySummary,
            sku: item.sku ?? matchedVariant.sku ?? productRow['sku']?.toString(),
            costPrice: netUnitCost,
            subtotal: lineSubtotal,
          ),
        );
      } else {
        // Simple product (no sellable variants)
        if (item.variantId != null) {
          throw StateError(
            'Variant id ${item.variantId} does not exist for product id ${item.productId}.',
          );
        }

        final double newProductWac = CostingUtils.calculateWeightedAverageCost(
          existingQuantity: oldParentQty,
          existingAverageCost: oldParentCost,
          purchasedQuantity: item.quantity,
          purchaseUnitCost: netUnitCost,
        );
        final int newParentQty = oldParentQty + item.quantity;

        final updated = await txn.rawUpdate(
          '''
          UPDATE products
          SET current_quantity = ?,
              buying_price = ?,
              updated_at = ?
          WHERE id = ?
        ''',
          [newParentQty, newProductWac, nowIso, item.productId],
        );
        if (updated != 1) {
          throw StateError(
            'Failed to update stock and cost for product id ${item.productId}.',
          );
        }

        normalizedItems.add(
          item.copyWith(
            productName: item.productName.trim().isNotEmpty
                ? item.productName.trim()
                : dbProductName,
            sku: item.sku ?? productRow['sku']?.toString(),
            costPrice: netUnitCost,
            subtotal: lineSubtotal,
          ),
        );
      }
    }

    final computedItemsTotal = normalizedItems.fold<double>(
      0.0,
      (sum, item) => sum + item.subtotal,
    );
    if (purchase.paidAmount > computedItemsTotal + _amountTolerance) {
      throw ArgumentError('Paid amount cannot exceed computed purchase total.');
    }

    // 2. Insert normalized purchase record
    final purchaseToStore = Purchase(
      id: purchase.id,
      supplierId: purchase.supplierId,
      supplierName: purchase.supplierName,
      invoiceNo: purchase.invoiceNo,
      totalAmount: purchase.totalAmount,
      paidAmount: purchase.paidAmount,
      dueAmount: purchase.dueAmount,
      paymentStatus: purchase.paymentStatus,
      paymentMethod: purchase.paymentMethod,
      purchaseDate: purchase.purchaseDate,
      notes: purchase.notes,
      items: normalizedItems,
    );
    final id = await txn.insert('purchases', purchaseToStore.toMap());

    // 3. If purchase has due amount and supplier exists, update supplier balance
    if (purchase.supplierId != null && purchase.dueAmount > 0) {
      await _supplierRepo.adjustSupplierBalance(
        purchase.supplierId!,
        purchase.dueAmount,
        executor: txn,
      );
    }

    return id;
  }

  // Get all purchases
  Future<List<Purchase>> getAllPurchases() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'purchases',
      orderBy: 'purchase_date DESC',
    );
    return maps.map((m) => Purchase.fromMap(m)).toList();
  }

  /// Records a purchase return atomically:
  /// - Validates return quantities against original purchase & prior returns.
  /// - Prevents duplicate full returns and insufficient-stock returns.
  /// - Deducts stock from the exact variant (or simple product) while leaving
  ///   WAC unchanged.
  /// - Protects unrelated supplier payables by reducing supplier balance ONLY
  ///   up to the remaining unpaid due attributable to this purchase, and stores
  ///   any paid-portion return value as `pending_refund_amount`.
  Future<int> addPurchaseReturn(
    PurchaseReturn ret,
    List<PurchaseItem> returnedItems, {
    DatabaseExecutor? executor,
  }) async {
    if (executor != null) {
      return await _addPurchaseReturnWithExecutor(executor, ret, returnedItems);
    }
    final Database db = await dbHelper.database;
    return await db.transaction(
      (txn) => _addPurchaseReturnWithExecutor(txn, ret, returnedItems),
    );
  }

  Future<int> _addPurchaseReturnWithExecutor(
    DatabaseExecutor txn,
    PurchaseReturn ret,
    List<PurchaseItem> returnedItems,
  ) async {
    if (returnedItems.isEmpty) {
      throw ArgumentError('Purchase return must include at least one item.');
    }
    if (ret.totalAmount.isNaN ||
        ret.totalAmount.isInfinite ||
        ret.totalAmount < 0) {
      throw ArgumentError('Return total amount cannot be negative.');
    }

    for (final item in returnedItems) {
      if (item.quantity <= 0) {
        throw ArgumentError(
          'Returned quantity for "${item.displayName}" must be greater than 0.',
        );
      }
    }

    // Verify supplier reference if supplied
    if (ret.supplierId != null) {
      final supplierRows = await txn.query(
        'suppliers',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [ret.supplierId],
        limit: 1,
      );
      if (supplierRows.isEmpty) {
        throw StateError('Supplier id ${ret.supplierId} does not exist.');
      }
    }

    double payableReduced = 0.0;
    double pendingRefundAmount = ret.totalAmount;

    if (ret.purchaseId != null) {
      final poRows = await txn.query(
        'purchases',
        where: 'id = ?',
        whereArgs: [ret.purchaseId],
        limit: 1,
      );
      if (poRows.isEmpty) {
        throw StateError('Original purchase id ${ret.purchaseId} not found.');
      }
      final originalPurchase = Purchase.fromMap(poRows.first);

      final priorRows = await txn.query(
        'purchase_returns',
        where: 'purchase_id = ?',
        whereArgs: [ret.purchaseId],
      );
      final priorReturns = priorRows.map(PurchaseReturn.fromMap).toList();

      // Aggregate originally purchased quantities per (productId, variantId)
      final originalQtyByKey = <String, int>{};
      for (final orig in originalPurchase.items) {
        final key = _itemKey(orig.productId, orig.variantId);
        originalQtyByKey[key] = (originalQtyByKey[key] ?? 0) + orig.quantity;
      }

      // Aggregate previously returned quantities & totals
      final priorQtyByKey = <String, int>{};
      double priorReturnedTotal = 0.0;
      double priorPayableReduced = 0.0;
      bool legacyFullReturnExists = false;

      for (final prior in priorReturns) {
        priorReturnedTotal += prior.totalAmount;
        priorPayableReduced += prior.payableReduced;
        final priorItems = prior.returnedItems;
        if (priorItems.isNotEmpty) {
          for (final pi in priorItems) {
            final key = _itemKey(pi.productId, pi.variantId);
            priorQtyByKey[key] = (priorQtyByKey[key] ?? 0) + pi.quantity;
          }
        } else {
          // Legacy return row without items_json
          if (originalPurchase.totalAmount <= 0 ||
              prior.totalAmount >=
                  originalPurchase.totalAmount - _amountTolerance) {
            legacyFullReturnExists = true;
          }
        }
      }

      if (legacyFullReturnExists) {
        throw StateError('This purchase has already been fully returned.');
      }

      // Validate return amount does not exceed remaining returnable amount
      if (originalPurchase.totalAmount > 0 &&
          ret.totalAmount >
              (originalPurchase.totalAmount - priorReturnedTotal) +
                  _amountTolerance) {
        throw ArgumentError(
          'Return amount exceeds the remaining returnable amount for this purchase.',
        );
      }

      // Validate requested return quantities per item against remaining qty
      final requestedQtyByKey = <String, int>{};
      for (final item in returnedItems) {
        final key = _itemKey(item.productId, item.variantId);
        requestedQtyByKey[key] = (requestedQtyByKey[key] ?? 0) + item.quantity;
      }

      if (originalQtyByKey.isNotEmpty) {
        for (final entry in requestedQtyByKey.entries) {
          final origQty = originalQtyByKey[entry.key] ?? 0;
          final alreadyReturned = priorQtyByKey[entry.key] ?? 0;
          final remainingQty = origQty - alreadyReturned;
          if (remainingQty <= 0) {
            throw StateError(
              'This purchase item has already been fully returned.',
            );
          }
          if (entry.value > remainingQty) {
            throw ArgumentError(
              'Return quantity (${entry.value}) exceeds remaining returnable quantity ($remainingQty).',
            );
          }
        }
      } else if (priorReturns.isNotEmpty) {
        throw StateError('This purchase has already been returned.');
      }

      // Compute supplier payable protection split:
      // Only reduce supplier payable up to remaining due attributable to THIS PO.
      final double remainingAttributableDue =
          (originalPurchase.dueAmount - priorPayableReduced) > 0
          ? (originalPurchase.dueAmount - priorPayableReduced)
          : 0.0;
      payableReduced = ret.totalAmount <= remainingAttributableDue
          ? ret.totalAmount
          : remainingAttributableDue;
      final double rawPending = ret.totalAmount - payableReduced;
      pendingRefundAmount = rawPending > 0.009 ? rawPending : 0.0;
    }

    final nowIso = DateTime.now().toIso8601String();
    final normalizedReturnedItems = <PurchaseItem>[];

    // 1. Validate stock availability and deduct stock (leaving WAC unchanged!)
    for (final item in returnedItems) {
      final productRows = await txn.query(
        'products',
        columns: ['id', 'name', 'sku', 'current_quantity'],
        where: 'id = ?',
        whereArgs: [item.productId],
        limit: 1,
      );
      if (productRows.isEmpty) {
        throw StateError('Product id ${item.productId} does not exist.');
      }
      final productRow = productRows.first;
      final String dbProductName = (productRow['name'] ?? item.productName)
          .toString();
      final int currentParentQty =
          (productRow['current_quantity'] as num?)?.toInt() ?? 0;

      if (item.variantId != null) {
        final variantRows = await txn.query(
          'product_variants',
          where: 'id = ? AND product_id = ?',
          whereArgs: [item.variantId, item.productId],
          limit: 1,
        );
        if (variantRows.isEmpty) {
          throw StateError(
            'Variant id ${item.variantId} does not belong to product id ${item.productId}.',
          );
        }
        final variant = SellableProductVariant.fromMap(variantRows.first);
        if (variant.stockQuantity < item.quantity) {
          throw StateError(
            'Insufficient stock to return ${item.quantity} unit(s) of "$dbProductName (${variant.displaySummary})". Available: ${variant.stockQuantity}.',
          );
        }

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

        normalizedReturnedItems.add(
          item.copyWith(
            productName: item.productName.trim().isNotEmpty
                ? item.productName.trim()
                : dbProductName,
            variantLabel:
                (item.variantLabel != null &&
                    item.variantLabel!.trim().isNotEmpty)
                ? item.variantLabel!.trim()
                : variant.displaySummary,
            sku: item.sku ?? variant.sku ?? productRow['sku']?.toString(),
          ),
        );
      } else {
        if (currentParentQty < item.quantity) {
          throw StateError(
            'Insufficient stock to return ${item.quantity} unit(s) of "$dbProductName". Available: $currentParentQty.',
          );
        }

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

        normalizedReturnedItems.add(
          item.copyWith(
            productName: item.productName.trim().isNotEmpty
                ? item.productName.trim()
                : dbProductName,
            sku: item.sku ?? productRow['sku']?.toString(),
          ),
        );
      }
    }

    // 2. Persist return record with item snapshots and payable/pending split
    final encodedItems = PurchaseItem.encodeList(normalizedReturnedItems);
    ret.itemsJson = encodedItems;
    ret.payableReduced = payableReduced;
    ret.pendingRefundAmount = pendingRefundAmount;

    final id = await txn.insert('purchase_returns', ret.toMap());

    // 3. Reduce supplier payable ONLY up to the attributable due amount
    if (ret.supplierId != null && payableReduced > 0) {
      await _supplierRepo.adjustSupplierBalance(
        ret.supplierId!,
        -payableReduced,
        executor: txn,
      );
    }

    return id;
  }

  // Get all purchase returns
  Future<List<PurchaseReturn>> getAllPurchaseReturns() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> maps = await db.query(
      'purchase_returns',
      orderBy: 'return_date DESC',
    );
    return maps.map((m) => PurchaseReturn.fromMap(m)).toList();
  }

  // Get total purchases amount
  Future<double> getTotalPurchasesAmount() async {
    Database db = await dbHelper.database;
    List<Map<String, dynamic>> res = await db.rawQuery(
      'SELECT SUM(total_amount) as total FROM purchases',
    );
    return (res.first['total'] as num?)?.toDouble() ?? 0.0;
  }
}
