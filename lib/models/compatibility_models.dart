import 'dart:convert';

/// Managed accessory category grouped into Mobile Accessories, Laptop
/// Accessories, or General/Other.
class AccessoryCategory {
  final int? id;
  final String name;
  final String groupType; // 'mobile', 'laptop', 'other'
  final bool isDefault;

  const AccessoryCategory({
    this.id,
    required this.name,
    required this.groupType,
    this.isDefault = false,
  });

  String get groupLabel {
    switch (groupType) {
      case 'mobile':
        return 'Mobile Accessories';
      case 'laptop':
        return 'Laptop Accessories';
      default:
        return 'General Accessories';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'group_type': groupType,
        'is_default': isDefault ? 1 : 0,
      };

  factory AccessoryCategory.fromMap(Map<String, dynamic> map) {
    return AccessoryCategory(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] ?? '').toString(),
      groupType: (map['group_type'] ?? 'mobile').toString(),
      isDefault: ((map['is_default'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}

/// Compatibility device brand master record (e.g. Apple, Samsung, Dell, HP).
class DeviceBrand {
  final int? id;
  final String name;
  final String deviceType; // 'mobile', 'laptop', 'both'

  const DeviceBrand({
    this.id,
    required this.name,
    this.deviceType = 'both',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'device_type': deviceType,
      };

  factory DeviceBrand.fromMap(Map<String, dynamic> map) {
    return DeviceBrand(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] ?? '').toString(),
      deviceType: (map['device_type'] ?? 'both').toString(),
    );
  }
}

/// Compatibility device model linked to a [DeviceBrand] and device type.
class DeviceModel {
  final int? id;
  final int brandId;
  final String brandName;
  final String name;
  final String deviceType; // 'mobile' | 'laptop'

  const DeviceModel({
    this.id,
    required this.brandId,
    required this.brandName,
    required this.name,
    required this.deviceType,
  });

  String get fullLabel =>
      brandName.isNotEmpty && !name.toLowerCase().startsWith(brandName.toLowerCase())
          ? '$brandName $name'
          : name;

  Map<String, dynamic> toMap() => {
        'id': id,
        'brand_id': brandId,
        'name': name,
        'device_type': deviceType,
      };

  factory DeviceModel.fromMap(Map<String, dynamic> map) {
    return DeviceModel(
      id: (map['id'] as num?)?.toInt(),
      brandId: (map['brand_id'] as num?)?.toInt() ?? 0,
      brandName: (map['brand_name'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      deviceType: (map['device_type'] ?? 'mobile').toString(),
    );
  }
}

/// Structured optional specifications for Mobile & Laptop accessories.
class ProductSpecifications {
  final String? connectorType;
  final String? wattage;
  final String? cableLength;
  final String? color;
  final String? capacity;
  final String? material;
  final String? warrantyPeriod;

  const ProductSpecifications({
    this.connectorType,
    this.wattage,
    this.cableLength,
    this.color,
    this.capacity,
    this.material,
    this.warrantyPeriod,
  });

  bool get isEmpty => nonEmptyEntries.isEmpty;

  Map<String, String> get nonEmptyEntries {
    final map = <String, String>{};
    if (connectorType != null && connectorType!.trim().isNotEmpty) {
      map['Connector'] = connectorType!.trim();
    }
    if (wattage != null && wattage!.trim().isNotEmpty) {
      map['Wattage'] = wattage!.trim();
    }
    if (cableLength != null && cableLength!.trim().isNotEmpty) {
      map['Cable Length'] = cableLength!.trim();
    }
    if (color != null && color!.trim().isNotEmpty) {
      map['Color'] = color!.trim();
    }
    if (capacity != null && capacity!.trim().isNotEmpty) {
      map['Capacity'] = capacity!.trim();
    }
    if (material != null && material!.trim().isNotEmpty) {
      map['Material'] = material!.trim();
    }
    if (warrantyPeriod != null && warrantyPeriod!.trim().isNotEmpty) {
      map['Warranty'] = warrantyPeriod!.trim();
    }
    return map;
  }

  Map<String, dynamic> toMap() => {
        if (connectorType != null && connectorType!.trim().isNotEmpty)
          'connector_type': connectorType!.trim(),
        if (wattage != null && wattage!.trim().isNotEmpty)
          'wattage': wattage!.trim(),
        if (cableLength != null && cableLength!.trim().isNotEmpty)
          'cable_length': cableLength!.trim(),
        if (color != null && color!.trim().isNotEmpty)
          'color': color!.trim(),
        if (capacity != null && capacity!.trim().isNotEmpty)
          'capacity': capacity!.trim(),
        if (material != null && material!.trim().isNotEmpty)
          'material': material!.trim(),
        if (warrantyPeriod != null && warrantyPeriod!.trim().isNotEmpty)
          'warranty_period': warrantyPeriod!.trim(),
      };

  String? toJsonString() {
    final map = toMap();
    if (map.isEmpty) return null;
    return jsonEncode(map);
  }

  factory ProductSpecifications.fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const ProductSpecifications();
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return ProductSpecifications(
        connectorType: decoded['connector_type']?.toString(),
        wattage: decoded['wattage']?.toString(),
        cableLength: decoded['cable_length']?.toString(),
        color: decoded['color']?.toString(),
        capacity: decoded['capacity']?.toString(),
        material: decoded['material']?.toString(),
        warrantyPeriod: decoded['warranty_period']?.toString(),
      );
    } catch (_) {
      return const ProductSpecifications();
    }
  }

  /// Returns the most relevant specification field keys for a given accessory
  /// category so the form surfaces useful fields without clutter.
  static Set<String> relevantKeysForCategory(String? category) {
    final c = (category ?? '').trim().toLowerCase();
    if (c.contains('cover') || c.contains('case')) {
      return {'color', 'material'};
    }
    if (c.contains('screen') || c.contains('protector') || c.contains('glass')) {
      return {'material', 'color'};
    }
    if (c.contains('charger') || c.contains('adapter')) {
      return {'connector_type', 'wattage', 'cable_length', 'color', 'warranty_period'};
    }
    if (c.contains('cable')) {
      return {'connector_type', 'cable_length', 'wattage', 'color', 'material', 'warranty_period'};
    }
    if (c.contains('power bank')) {
      return {'capacity', 'wattage', 'connector_type', 'color', 'warranty_period'};
    }
    if (c.contains('earphone') || c.contains('headphone') || c.contains('speaker')) {
      return {'connector_type', 'color', 'warranty_period'};
    }
    if (c.contains('battery') || c.contains('batteries')) {
      return {'capacity', 'wattage', 'warranty_period'};
    }
    if (c.contains('ram') || c.contains('ssd')) {
      return {'capacity', 'connector_type', 'warranty_period'};
    }
    if (c.contains('hub')) {
      return {'connector_type', 'wattage', 'cable_length', 'color', 'warranty_period'};
    }
    if (c.contains('bag') || c.contains('stand') || c.contains('cooling')) {
      return {'color', 'material', 'warranty_period'};
    }
    if (c.contains('keyboard') || c.contains('mouse') || c.contains('mice')) {
      return {'connector_type', 'color', 'warranty_period'};
    }
    return {
      'connector_type',
      'wattage',
      'cable_length',
      'color',
      'capacity',
      'material',
      'warranty_period',
    };
  }
}

/// Sellable accessory variant stored in `product_variants` with its own optional
/// SKU, barcode, and stock quantity.
class SellableProductVariant {
  final int? id;
  final int? productId;
  final String variantLabel;
  final String? color;
  final String? connectorType;
  final String? cableLength;
  final String? wattage;
  final String? otherOption;
  final String? sku;
  final String? barcode;
  final int stockQuantity;
  final double priceAdjustment;

  const SellableProductVariant({
    this.id,
    this.productId,
    required this.variantLabel,
    this.color,
    this.connectorType,
    this.cableLength,
    this.wattage,
    this.otherOption,
    this.sku,
    this.barcode,
    this.stockQuantity = 0,
    this.priceAdjustment = 0.0,
  });

  String get displaySummary {
    final parts = <String>[
      if (color != null && color!.trim().isNotEmpty) color!.trim(),
      if (connectorType != null && connectorType!.trim().isNotEmpty)
        connectorType!.trim(),
      if (cableLength != null && cableLength!.trim().isNotEmpty)
        cableLength!.trim(),
      if (wattage != null && wattage!.trim().isNotEmpty) wattage!.trim(),
      if (otherOption != null && otherOption!.trim().isNotEmpty)
        otherOption!.trim(),
    ];
    return parts.isEmpty ? variantLabel : parts.join(' • ');
  }

  Map<String, dynamic> toMap({int? overrideProductId}) => {
        if (id != null) 'id': id,
        'product_id': overrideProductId ?? productId,
        'variant_label': variantLabel,
        'color': color,
        'connector_type': connectorType,
        'cable_length': cableLength,
        'wattage': wattage,
        'other_option': otherOption,
        'sku': sku,
        'barcode': barcode,
        'stock_quantity': stockQuantity,
        'price_adjustment': priceAdjustment,
      };

  factory SellableProductVariant.fromMap(Map<String, dynamic> map) {
    return SellableProductVariant(
      id: (map['id'] as num?)?.toInt(),
      productId: (map['product_id'] as num?)?.toInt(),
      variantLabel: (map['variant_label'] ?? '').toString(),
      color: map['color']?.toString(),
      connectorType: map['connector_type']?.toString(),
      cableLength: map['cable_length']?.toString(),
      wattage: map['wattage']?.toString(),
      otherOption: map['other_option']?.toString(),
      sku: map['sku']?.toString(),
      barcode: map['barcode']?.toString(),
      stockQuantity: (map['stock_quantity'] as num?)?.toInt() ?? 0,
      priceAdjustment: (map['price_adjustment'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

