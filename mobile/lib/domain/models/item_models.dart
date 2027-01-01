class Item {
  const Item({
    required this.id,
    required this.shopId,
    required this.skuCode,
    required this.name,
    required this.baseUomId,
    this.description,
    this.imagePath,
    this.latestPurchaseCostPaise,
    this.latestPurchaseAt,
    this.isActive = true,
  });

  final String id;
  final String shopId;
  final String skuCode;
  final String name;
  final String? description;
  final String baseUomId;
  final String? imagePath;
  final int? latestPurchaseCostPaise;
  final String? latestPurchaseAt;
  final bool isActive;

  Map<String, Object?> toMap() => {
        'id': id,
        'shop_id': shopId,
        'sku_code': skuCode,
        'name': name,
        'description': description,
        'base_uom_id': baseUomId,
        'image_path': imagePath,
        'latest_purchase_cost_paise': latestPurchaseCostPaise,
        'latest_purchase_at': latestPurchaseAt,
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  factory Item.fromMap(Map<String, Object?> map) => Item(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        skuCode: map['sku_code'] as String,
        name: map['name'] as String,
        description: map['description'] as String?,
        baseUomId: map['base_uom_id'] as String,
        imagePath: map['image_path'] as String?,
        latestPurchaseCostPaise: map['latest_purchase_cost_paise'] as int?,
        latestPurchaseAt: map['latest_purchase_at'] as String?,
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );
}

class ItemUomConversion {
  const ItemUomConversion({
    required this.id,
    required this.shopId,
    required this.itemId,
    required this.uomId,
    required this.factorToBase,
    this.isActive = true,
  });

  final String id;
  final String shopId;
  final String itemId;
  final String uomId;
  final int factorToBase;
  final bool isActive;

  Map<String, Object?> toMap() => {
        'id': id,
        'shop_id': shopId,
        'item_id': itemId,
        'uom_id': uomId,
        'factor_to_base': factorToBase,
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  factory ItemUomConversion.fromMap(Map<String, Object?> map) =>
      ItemUomConversion(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        itemId: map['item_id'] as String,
        uomId: map['uom_id'] as String,
        factorToBase: map['factor_to_base'] as int,
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );
}

class PricePack {
  const PricePack({
    required this.id,
    required this.shopId,
    required this.itemId,
    required this.uomId,
    required this.packQty,
    required this.baseQty,
    required this.pricePaise,
    this.status = 'active',
  });

  final String id;
  final String shopId;
  final String itemId;
  final String uomId;
  final int packQty;
  final int baseQty;
  final int pricePaise;
  final String status;

  Map<String, Object?> toMap() => {
        'id': id,
        'shop_id': shopId,
        'item_id': itemId,
        'uom_id': uomId,
        'pack_qty': packQty,
        'base_qty': baseQty,
        'price_paise': pricePaise,
        'status': status,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  factory PricePack.fromMap(Map<String, Object?> map) => PricePack(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        itemId: map['item_id'] as String,
        uomId: map['uom_id'] as String,
        packQty: map['pack_qty'] as int,
        baseQty: map['base_qty'] as int,
        pricePaise: map['price_paise'] as int,
        status: (map['status'] as String?) ?? 'active',
      );
}

class ItemSummary {
  const ItemSummary({
    required this.item,
    required this.baseUomCode,
    required this.stockBase,
    required this.pricePacks,
    required this.conversions,
  });

  final Item item;
  final String baseUomCode;
  final int stockBase;
  final List<PricePack> pricePacks;
  final List<ItemUomConversion> conversions;

  bool get isNegativeStock => stockBase < 0;
}
