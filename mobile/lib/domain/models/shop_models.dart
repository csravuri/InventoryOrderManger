class Shop {
  const Shop({
    required this.id,
    required this.name,
    required this.code,
    required this.role,
    this.orgId,
    this.currencyCode = 'INR',
    this.phone,
    this.address,
    this.isActive = true,
  });

  final String id;
  final String? orgId;
  final String name;
  final String code;
  final String role; // 'owner' | 'worker'
  final String currencyCode;
  final String? phone;
  final String? address;
  final bool isActive;

  bool get isOwner => role == 'owner';

  Map<String, Object?> toMap() => {
        'id': id,
        'org_id': orgId,
        'name': name,
        'code': code,
        'role': role,
        'currency_code': currencyCode,
        'phone': phone,
        'address': address,
        'is_active': isActive ? 1 : 0,
      };

  factory Shop.fromMap(Map<String, Object?> map) => Shop(
        id: map['id'] as String,
        orgId: map['org_id'] as String?,
        name: map['name'] as String,
        code: map['code'] as String,
        role: (map['role'] as String?) ?? 'worker',
        currencyCode: (map['currency_code'] as String?) ?? 'INR',
        phone: map['phone'] as String?,
        address: map['address'] as String?,
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );

  factory Shop.fromJson(Map<String, dynamic> json) => Shop(
        id: json['id'] as String,
        orgId: json['org_id'] as String?,
        name: json['name'] as String,
        code: json['code'] as String,
        role: (json['role'] as String?) ?? 'worker',
        currencyCode: (json['currency_code'] as String?) ?? 'INR',
        phone: json['phone'] as String?,
        address: json['address'] as String?,
        isActive: (json['is_active'] as bool?) ?? true,
      );
}

class ShopMember {
  const ShopMember({
    required this.id,
    required this.userId,
    required this.role,
    this.displayName,
    this.email,
    this.isActive = true,
  });

  final String id;
  final String userId;
  final String role;
  final String? displayName;
  final String? email;
  final bool isActive;

  factory ShopMember.fromJson(Map<String, dynamic> json) => ShopMember(
        id: json['id'] as String,
        userId: json['user_id'] as String,
        role: json['role'] as String,
        displayName: json['display_name'] as String?,
        email: json['email'] as String?,
        isActive: (json['is_active'] as bool?) ?? true,
      );
}

class Uom {
  const Uom({
    required this.id,
    required this.shopId,
    required this.code,
    required this.name,
    this.isActive = true,
  });

  final String id;
  final String shopId;
  final String code;
  final String name;
  final bool isActive;

  Map<String, Object?> toMap() => {
        'id': id,
        'shop_id': shopId,
        'code': code,
        'name': name,
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  factory Uom.fromMap(Map<String, Object?> map) => Uom(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        code: map['code'] as String,
        name: map['name'] as String,
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );

  factory Uom.fromJson(Map<String, dynamic> json) => Uom(
        id: json['id'] as String,
        shopId: json['shop_id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        isActive: json['is_active'] is bool
            ? json['is_active'] as bool
            : (json['is_active'] as int? ?? 1) == 1,
      );
}
