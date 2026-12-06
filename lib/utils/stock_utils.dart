import '../models/compatibility_models.dart';
import '../models/product_model.dart';

/// Shared pure helpers for consistent cross-module stock computation and status
/// classification across POS, Products, In-Stock, Low-Stock, Dashboard, and Reports.
class StockUtils {
  StockUtils._();

  /// Returns the exact raw sum of variant stock quantities (never clamps
  /// negative values so discrepancies remain observable).
  static int sumVariantStock(List<SellableProductVariant> variants) {
    return variants.fold<int>(0, (sum, v) => sum + v.stockQuantity);
  }

  /// Returns the canonical effective stock quantity for [product]:
  /// - Variant products: exact sum of `product_variants.stock_quantity`.
  /// - Simple products: `products.current_quantity`.
  ///
  /// Does not clamp negative values to zero; callers computing non-negative
  /// totals should handle clamping explicitly at display/valuation boundaries.
  static int effectiveStock(
    Product product, [
    List<SellableProductVariant> variants = const [],
  ]) {
    if (variants.isNotEmpty) {
      return sumVariantStock(variants);
    }
    return product.currentQuantity;
  }

  /// Returns whether a variant product's cached `products.current_quantity`
  /// differs from the sum of its variant stock quantities.
  static bool hasParentVariantDrift(
    Product product,
    List<SellableProductVariant> variants,
  ) {
    if (variants.isEmpty) return false;
    return product.currentQuantity != sumVariantStock(variants);
  }

  static bool isOutOfStock(int quantity) => quantity <= 0;

  static bool isLowStock(int quantity, int minStockLevel) =>
      quantity > 0 && quantity < minStockLevel;

  static bool isInStock(int quantity) => quantity > 0;

  static bool isHealthyStock(int quantity, int minStockLevel) =>
      quantity > 0 && quantity >= minStockLevel;

  static bool isOverStock(int quantity, int maxStockLevel) =>
      quantity > maxStockLevel;
}
