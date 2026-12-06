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
/// Persisted inside the existing `products.specifications_json` JSON column
/// (no SQLite schema migration required).
class ProductSpecifications {
  final String? connectorType;
  final String? wattage;
  final String? cableLength;
  final String? color;
  final String? capacity;
  final String? material;
  final String? warrantyPeriod;
  final String? output;
  final String? connectionType;
  final String? protectorType;
  final String? laptopSize;
  final String? interfaceType;
  final String? accessoryType;
  final String? size;

  const ProductSpecifications({
    this.connectorType,
    this.wattage,
    this.cableLength,
    this.color,
    this.capacity,
    this.material,
    this.warrantyPeriod,
    this.output,
    this.connectionType,
    this.protectorType,
    this.laptopSize,
    this.interfaceType,
    this.accessoryType,
    this.size,
  });

  bool get isEmpty => nonEmptyEntries.isEmpty;

  Map<String, String> get nonEmptyEntries {
    final map = <String, String>{};
    if (connectorType != null && connectorType!.trim().isNotEmpty) {
      map['Connector Type'] = connectorType!.trim();
    }
    if (wattage != null && wattage!.trim().isNotEmpty) {
      map['Wattage'] = wattage!.trim();
    }
    if (cableLength != null && cableLength!.trim().isNotEmpty) {
      map['Cable Length'] = cableLength!.trim();
    }
    if (output != null && output!.trim().isNotEmpty) {
      map['Output'] = output!.trim();
    }
    if (connectionType != null && connectionType!.trim().isNotEmpty) {
      map['Connection Type'] = connectionType!.trim();
    }
    if (protectorType != null && protectorType!.trim().isNotEmpty) {
      map['Protector Type'] = protectorType!.trim();
    }
    if (laptopSize != null && laptopSize!.trim().isNotEmpty) {
      map['Laptop Size'] = laptopSize!.trim();
    }
    if (interfaceType != null && interfaceType!.trim().isNotEmpty) {
      map['Interface'] = interfaceType!.trim();
    }
    if (accessoryType != null && accessoryType!.trim().isNotEmpty) {
      map['Type'] = accessoryType!.trim();
    }
    if (color != null && color!.trim().isNotEmpty) {
      map['Color'] = color!.trim();
    }
    if (size != null && size!.trim().isNotEmpty) {
      map['Size'] = size!.trim();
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
        if (output != null && output!.trim().isNotEmpty)
          'output': output!.trim(),
        if (connectionType != null && connectionType!.trim().isNotEmpty)
          'connection_type': connectionType!.trim(),
        if (protectorType != null && protectorType!.trim().isNotEmpty)
          'protector_type': protectorType!.trim(),
        if (laptopSize != null && laptopSize!.trim().isNotEmpty)
          'laptop_size': laptopSize!.trim(),
        if (interfaceType != null && interfaceType!.trim().isNotEmpty)
          'interface_type': interfaceType!.trim(),
        if (accessoryType != null && accessoryType!.trim().isNotEmpty)
          'accessory_type': accessoryType!.trim(),
        if (size != null && size!.trim().isNotEmpty) 'size': size!.trim(),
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
        output: decoded['output']?.toString(),
        connectionType: decoded['connection_type']?.toString(),
        protectorType: decoded['protector_type']?.toString(),
        laptopSize: decoded['laptop_size']?.toString(),
        interfaceType: decoded['interface_type']?.toString(),
        accessoryType: decoded['accessory_type']?.toString(),
        size: decoded['size']?.toString(),
      );
    } catch (_) {
      return const ProductSpecifications();
    }
  }

  static bool isClothingCategory(String? category) {
    final c = (category ?? '').trim().toLowerCase();
    if (c.isEmpty) return false;
    return c.contains('cloth') ||
        c.contains('apparel') ||
        c.contains('garment') ||
        c.contains('fashion') ||
        c.contains('shirt') ||
        c.contains('pant') ||
        c.contains('jeans') ||
        c.contains('dress') ||
        c.contains('jacket') ||
        c.contains('kurta') ||
        c.contains('shoe') ||
        c.contains('footwear') ||
        c.contains('wear');
  }

  /// Returns only the relevant specification keys for the selected product
  /// category so users never see irrelevant specification fields.
  static List<String> relevantKeysForCategory(String? category) {
    final c = (category ?? '').trim().toLowerCase();
    if (c.isEmpty) return const [];

    if (isClothingCategory(c)) {
      return const ['size', 'color', 'material'];
    }
    if (c.contains('laptop') && c.contains('charger')) {
      return const ['connector_type', 'wattage'];
    }
    if (c.contains('charger') || c.contains('adapter')) {
      return const ['connector_type', 'wattage'];
    }
    if (c.contains('cable')) {
      return const ['connector_type', 'cable_length'];
    }
    if (c.contains('power bank')) {
      return const ['capacity', 'output'];
    }
    if (c.contains('earphone') ||
        c.contains('headphone') ||
        c.contains('speaker') ||
        c.contains('audio')) {
      return const ['connection_type', 'connector_type'];
    }
    if (c.contains('cover') || c.contains('case')) {
      return const ['color', 'material'];
    }
    if (c.contains('screen') || c.contains('protector') || c.contains('glass')) {
      return const ['protector_type'];
    }
    if (c.contains('bag') || c.contains('sleeve')) {
      return const ['laptop_size', 'material'];
    }
    if (c.contains('keyboard') || c.contains('mouse') || c.contains('mice')) {
      return const ['connection_type', 'interface_type'];
    }
    if (c.contains('ram') || c.contains('ssd') || c.contains('storage')) {
      return const ['capacity', 'interface_type', 'accessory_type'];
    }
    if (c.contains('hub')) {
      return const ['connector_type', 'interface_type', 'wattage'];
    }
    if (c.contains('battery') || c.contains('batteries')) {
      return const ['capacity', 'wattage'];
    }
    if (c.contains('stand') || c.contains('cooling')) {
      return const ['material', 'color'];
    }
    return const ['color', 'material'];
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
  final double? buyingPrice;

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
    this.buyingPrice,
  });

  double effectiveBuyingPrice(double parentBuyingPrice) =>
      buyingPrice ?? parentBuyingPrice;

  SellableProductVariant copyWith({
    int? id,
    int? productId,
    String? variantLabel,
    String? color,
    String? connectorType,
    String? cableLength,
    String? wattage,
    String? otherOption,
    String? sku,
    String? barcode,
    int? stockQuantity,
    double? priceAdjustment,
    double? buyingPrice,
  }) {
    return SellableProductVariant(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      variantLabel: variantLabel ?? this.variantLabel,
      color: color ?? this.color,
      connectorType: connectorType ?? this.connectorType,
      cableLength: cableLength ?? this.cableLength,
      wattage: wattage ?? this.wattage,
      otherOption: otherOption ?? this.otherOption,
      sku: sku ?? this.sku,
      barcode: barcode ?? this.barcode,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      priceAdjustment: priceAdjustment ?? this.priceAdjustment,
      buyingPrice: buyingPrice ?? this.buyingPrice,
    );
  }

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
        if (buyingPrice != null) 'buying_price': buyingPrice,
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
      buyingPrice: (map['buying_price'] as num?)?.toDouble(),
    );
  }
}

