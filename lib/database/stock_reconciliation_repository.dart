import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../models/compatibility_models.dart';
import '../models/product_model.dart';
import 'database_helper.dart';
import 'settings_repository.dart';

enum StockDiscrepancyType {
  parentVariantMismatch,
  negativeParentStock,
  negativeVariantStock,
}

class StockDiscrepancy {
  final int productId;
  final String productName;
  final String? sku;
  final StockDiscrepancyType type;
  final int parentQuantity;
  final int? summedVariantQuantity;
  final int? variantId;
  final String? variantLabel;
  final int? variantQuantity;
  final String description;

  const StockDiscrepancy({
    required this.productId,
    required this.productName,
    this.sku,
    required this.type,
    required this.parentQuantity,
    this.summedVariantQuantity,
    this.variantId,
    this.variantLabel,
    this.variantQuantity,
    required this.description,
  });

  int get delta => summedVariantQuantity != null
      ? (parentQuantity - summedVariantQuantity!)
      : parentQuantity;
}

class StockReconciliationReport {
  final DateTime generatedAt;
  final int totalProductsChecked;
  final int variantProductsChecked;
  final List<StockDiscrepancy> discrepancies;

  const StockReconciliationReport({
    required this.generatedAt,
    required this.totalProductsChecked,
    required this.variantProductsChecked,
    required this.discrepancies,
  });

  bool get hasDiscrepancies => discrepancies.isNotEmpty;

  int get mismatchCount => discrepancies
      .where((d) => d.type == StockDiscrepancyType.parentVariantMismatch)
      .length;

  int get negativeStockCount => discrepancies
      .where(
        (d) =>
            d.type == StockDiscrepancyType.negativeParentStock ||
            d.type == StockDiscrepancyType.negativeVariantStock,
      )
      .length;
}

class StockReconciliationActionResult {
  final int productId;
  final String productName;
  final int previousParentQuantity;
  final int newParentQuantity;
  final String reason;
  final DateTime reconciledAt;

  const StockReconciliationActionResult({
    required this.productId,
    required this.productName,
    required this.previousParentQuantity,
    required this.newParentQuantity,
    required this.reason,
    required this.reconciledAt,
  });

  Map<String, dynamic> toMap() => {
    'product_id': productId,
    'product_name': productName,
    'previous_parent_quantity': previousParentQuantity,
    'new_parent_quantity': newParentQuantity,
    'reason': reason,
    'reconciled_at': reconciledAt.toIso8601String(),
  };

  factory StockReconciliationActionResult.fromMap(Map<String, dynamic> map) {
    return StockReconciliationActionResult(
      productId: (map['product_id'] as num?)?.toInt() ?? 0,
      productName: (map['product_name'] ?? '').toString(),
      previousParentQuantity:
          (map['previous_parent_quantity'] as num?)?.toInt() ?? 0,
      newParentQuantity: (map['new_parent_quantity'] as num?)?.toInt() ?? 0,
      reason: (map['reason'] ?? '').toString(),
      reconciledAt: map['reconciled_at'] != null
          ? DateTime.parse(map['reconciled_at'].toString())
          : DateTime.now(),
    );
  }
}

/// Read-only stock discrepancy detector and explicit, auditable reconciliation
/// handler.
///
/// Inspection NEVER mutates any stock record. Explicit reconciliation runs only
/// when invoked for a specific product with a documented reason and logs every
/// adjustment in `app_settings` (`stock_reconciliation_audit_log`).
class StockReconciliationRepository {
  static const String auditLogSettingsKey = 'stock_reconciliation_audit_log';

  final DatabaseHelper _dbHelper = DatabaseHelper();
  final SettingsRepository _settingsRepo = SettingsRepository();

  /// Strictly read-only scan of all products and variants to detect:
  /// 1. Parent `products.current_quantity` != `SUM(product_variants.stock_quantity)`.
  /// 2. Negative `products.current_quantity`.
  /// 3. Negative `product_variants.stock_quantity`.
  Future<StockReconciliationReport> inspectStockConsistency({
    DatabaseExecutor? executor,
  }) async {
    final DatabaseExecutor exec = executor ?? await _dbHelper.database;

    final productMaps = await exec.query('products', orderBy: 'id ASC');
    final variantMaps = await exec.query(
      'product_variants',
      orderBy: 'product_id ASC, id ASC',
    );

    final variantsByProductId = <int, List<SellableProductVariant>>{};
    for (final row in variantMaps) {
      final v = SellableProductVariant.fromMap(row);
      if (v.productId != null) {
        variantsByProductId.putIfAbsent(v.productId!, () => []).add(v);
      }
    }

    final discrepancies = <StockDiscrepancy>[];
    int variantProductsChecked = 0;

    for (final pMap in productMaps) {
      final product = Product.fromMap(pMap);
      final pid = product.id;
      if (pid == null) continue;

      final variants = variantsByProductId[pid] ?? const [];
      if (variants.isNotEmpty) {
        variantProductsChecked++;
      }

      if (product.currentQuantity < 0) {
        discrepancies.add(
          StockDiscrepancy(
            productId: pid,
            productName: product.name,
            sku: product.sku,
            type: StockDiscrepancyType.negativeParentStock,
            parentQuantity: product.currentQuantity,
            description:
                'Product "${product.name}" has negative parent stock (${product.currentQuantity}).',
          ),
        );
      }

      if (variants.isNotEmpty) {
        int summed = 0;
        for (final v in variants) {
          summed += v.stockQuantity;
          if (v.stockQuantity < 0) {
            discrepancies.add(
              StockDiscrepancy(
                productId: pid,
                productName: product.name,
                sku: v.sku ?? product.sku,
                type: StockDiscrepancyType.negativeVariantStock,
                parentQuantity: product.currentQuantity,
                summedVariantQuantity: null,
                variantId: v.id,
                variantLabel: v.displaySummary,
                variantQuantity: v.stockQuantity,
                description:
                    'Variant "${product.name} (${v.displaySummary})" has negative stock (${v.stockQuantity}).',
              ),
            );
          }
        }

        if (product.currentQuantity != summed) {
          discrepancies.add(
            StockDiscrepancy(
              productId: pid,
              productName: product.name,
              sku: product.sku,
              type: StockDiscrepancyType.parentVariantMismatch,
              parentQuantity: product.currentQuantity,
              summedVariantQuantity: summed,
              description:
                  'Product "${product.name}" parent stock (${product.currentQuantity}) differs from summed variant stock ($summed).',
            ),
          );
        }
      }
    }

    return StockReconciliationReport(
      generatedAt: DateTime.now(),
      totalProductsChecked: productMaps.length,
      variantProductsChecked: variantProductsChecked,
      discrepancies: discrepancies,
    );
  }

  /// Explicitly reconciles a single variant product's cached parent stock
  /// (`products.current_quantity`) to match `SUM(product_variants.stock_quantity)`
  /// inside a transaction and appends an audit log entry.
  ///
  /// Refuses to run if [reason] is empty, if the product has no variants, or if
  /// any variant has negative stock (which must be resolved explicitly first).
  Future<StockReconciliationActionResult> reconcileParentStockToVariantSum(
    int productId, {
    required String reason,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw ArgumentError(
        'An explicit audit reason is required to reconcile stock.',
      );
    }

    final db = await _dbHelper.database;
    final now = DateTime.now();

    return await db.transaction((txn) async {
      final productRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (productRows.isEmpty) {
        throw StateError('Product id $productId not found.');
      }
      final product = Product.fromMap(productRows.first);

      final variantRows = await txn.query(
        'product_variants',
        where: 'product_id = ?',
        whereArgs: [productId],
        orderBy: 'id ASC',
      );
      if (variantRows.isEmpty) {
        throw StateError(
          'Product "${product.name}" has no variants to reconcile against.',
        );
      }

      int summed = 0;
      for (final row in variantRows) {
        final v = SellableProductVariant.fromMap(row);
        if (v.stockQuantity < 0) {
          throw StateError(
            'Cannot reconcile "${product.name}" while variant "${v.displaySummary}" has negative stock (${v.stockQuantity}).',
          );
        }
        summed += v.stockQuantity;
      }

      final updated = await txn.rawUpdate(
        '''
        UPDATE products
        SET current_quantity = ?, updated_at = ?
        WHERE id = ?
      ''',
        [summed, now.toIso8601String(), productId],
      );
      if (updated != 1) {
        throw StateError('Failed to update parent stock for product id $productId.');
      }

      final result = StockReconciliationActionResult(
        productId: productId,
        productName: product.name,
        previousParentQuantity: product.currentQuantity,
        newParentQuantity: summed,
        reason: trimmedReason,
        reconciledAt: now,
      );

      final existingLog = await _readAuditLogWithExecutor(txn);
      existingLog.add(result);
      await _settingsRepo.setSetting(
        auditLogSettingsKey,
        jsonEncode(existingLog.map((e) => e.toMap()).toList()),
        executor: txn,
      );

      return result;
    });
  }

  /// Returns all explicitly approved and executed reconciliation audit entries.
  Future<List<StockReconciliationActionResult>>
  getReconciliationAuditLog() async {
    final db = await _dbHelper.database;
    return await _readAuditLogWithExecutor(db);
  }

  Future<List<StockReconciliationActionResult>> _readAuditLogWithExecutor(
    DatabaseExecutor exec,
  ) async {
    final rows = await exec.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [auditLogSettingsKey],
      limit: 1,
    );
    if (rows.isEmpty) return [];
    final raw = rows.first['value']?.toString();
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map(
              (m) => StockReconciliationActionResult.fromMap(
                Map<String, dynamic>.from(m),
              ),
            )
            .toList();
      }
    } catch (_) {}
    return [];
  }
}
