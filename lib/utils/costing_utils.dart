import '../models/compatibility_models.dart';
import '../models/product_model.dart';

/// Pure costing and inventory valuation helpers for Weighted Average Cost (WAC).
class CostingUtils {
  CostingUtils._();

  static const double _epsilon = 1e-6;

  /// Calculates the effective net purchase unit cost after applying a flat
  /// currency discount across [quantity] units:
  ///
  /// `Net Unit Cost = ((Quantity * Gross Unit Cost) - Discount) / Quantity`
  ///
  /// Preserves full double precision without premature rounding.
  static double calculateNetPurchaseUnitCost({
    required int quantity,
    required double grossUnitCost,
    double discountAmount = 0.0,
  }) {
    if (quantity <= 0) {
      throw ArgumentError.value(
        quantity,
        'quantity',
        'Purchased quantity must be greater than 0.',
      );
    }
    if (grossUnitCost.isNaN || grossUnitCost.isInfinite || grossUnitCost < 0) {
      throw ArgumentError.value(
        grossUnitCost,
        'grossUnitCost',
        'Purchase unit cost cannot be negative.',
      );
    }
    if (discountAmount.isNaN ||
        discountAmount.isInfinite ||
        discountAmount < 0) {
      throw ArgumentError.value(
        discountAmount,
        'discountAmount',
        'Discount amount cannot be negative.',
      );
    }

    final grossTotal = quantity * grossUnitCost;
    if (discountAmount > grossTotal + _epsilon) {
      throw ArgumentError.value(
        discountAmount,
        'discountAmount',
        'Discount cannot exceed gross purchase amount.',
      );
    }

    final rawNetTotal = grossTotal - discountAmount;
    final netTotal = rawNetTotal < 0 ? 0.0 : rawNetTotal;
    return netTotal / quantity;
  }

  /// Calculates the new Weighted Average Cost (WAC) independently for a single
  /// inventory unit (either one sellable variant or one simple product):
  ///
  /// `New WAC = ((Old Qty * Old WAC) + (Purchased Qty * Net Unit Cost)) / (Old Qty + Purchased Qty)`
  ///
  /// If [existingQuantity] is zero or negative, returns [purchaseUnitCost].
  static double calculateWeightedAverageCost({
    required int existingQuantity,
    required double existingAverageCost,
    required int purchasedQuantity,
    required double purchaseUnitCost,
  }) {
    if (purchasedQuantity <= 0) {
      throw ArgumentError.value(
        purchasedQuantity,
        'purchasedQuantity',
        'Purchased quantity must be greater than 0.',
      );
    }
    if (purchaseUnitCost.isNaN ||
        purchaseUnitCost.isInfinite ||
        purchaseUnitCost < 0) {
      throw ArgumentError.value(
        purchaseUnitCost,
        'purchaseUnitCost',
        'Purchase unit cost cannot be negative.',
      );
    }
    if (existingAverageCost.isNaN || existingAverageCost.isInfinite) {
      throw ArgumentError.value(
        existingAverageCost,
        'existingAverageCost',
        'Existing average cost must be finite.',
      );
    }

    if (existingQuantity <= 0) {
      return purchaseUnitCost;
    }

    final safeExistingCost =
        existingAverageCost < 0 ? 0.0 : existingAverageCost;
    final totalQty = existingQuantity + purchasedQuantity;
    final totalCost =
        (existingQuantity * safeExistingCost) +
        (purchasedQuantity * purchaseUnitCost);
    return totalCost / totalQty;
  }

  /// Returns the effective buying cost for a product or specific variant.
  static double effectiveBuyingPrice({
    required Product product,
    SellableProductVariant? variant,
  }) {
    if (variant != null && variant.buyingPrice != null) {
      return variant.buyingPrice!;
    }
    return product.buyingPrice;
  }

  /// Computes inventory cost valuation for a single product without double-counting:
  /// - Variant products: `Σ(MAX(0, variant.stockQuantity) * variant.buyingPrice)`
  /// - Simple products: `MAX(0, product.currentQuantity) * product.buyingPrice`
  static double calculateProductInventoryCostValue({
    required Product product,
    List<SellableProductVariant> variants = const [],
  }) {
    if (variants.isNotEmpty) {
      return variants.fold<double>(0.0, (sum, v) {
        final qty = v.stockQuantity > 0 ? v.stockQuantity : 0;
        final unitCost = v.buyingPrice ?? product.buyingPrice;
        return sum + (qty * unitCost);
      });
    }
    final qty = product.currentQuantity > 0 ? product.currentQuantity : 0;
    return qty * product.buyingPrice;
  }

  /// Formats a decimal cost value for text inputs without truncating decimals
  /// (e.g., `150.0` -> `'150'`, `125.5` -> `'125.5'`, `125.25` -> `'125.25'`).
  static String formatDecimalInput(double value, {int maxDecimals = 2}) {
    if (value.isNaN || value.isInfinite) return '0';
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    var formatted = value.toStringAsFixed(maxDecimals);
    if (formatted.contains('.')) {
      formatted = formatted.replaceFirst(RegExp(r'0+$'), '');
      formatted = formatted.replaceFirst(RegExp(r'\.$'), '');
    }
    return formatted;
  }
}
