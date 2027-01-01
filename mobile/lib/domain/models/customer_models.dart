class Customer {
  const Customer({
    required this.id,
    required this.shopId,
    required this.name,
    this.phone,
    this.address,
    this.notes,
    this.isActive = true,
  });

  final String id;
  final String shopId;
  final String name;
  final String? phone;
  final String? address;
  final String? notes;
  final bool isActive;

  Map<String, Object?> toMap() => {
        'id': id,
        'shop_id': shopId,
        'name': name,
        'phone': phone,
        'address': address,
        'notes': notes,
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  factory Customer.fromMap(Map<String, Object?> map) => Customer(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        address: map['address'] as String?,
        notes: map['notes'] as String?,
        isActive: (map['is_active'] as int? ?? 1) == 1,
      );
}

class CustomerSummary {
  const CustomerSummary({
    required this.customer,
    required this.netBalancePaise,
  });

  final Customer customer;

  /// Positive => customer owes money (outstanding).
  /// Negative => shop holds advance/credit for customer.
  final int netBalancePaise;

  int get outstandingPaise => netBalancePaise > 0 ? netBalancePaise : 0;
  int get advancePaise => netBalancePaise < 0 ? -netBalancePaise : 0;
}

class CustomerLedgerEntry {
  const CustomerLedgerEntry({
    required this.id,
    required this.shopId,
    required this.customerId,
    required this.entryType,
    required this.amountPaise,
    required this.refType,
    required this.refId,
    required this.eventTime,
    this.notes,
  });

  final String id;
  final String shopId;
  final String customerId;
  final String entryType;
  final int amountPaise;
  final String refType;
  final String refId;
  final String? notes;
  final DateTime eventTime;

  factory CustomerLedgerEntry.fromMap(Map<String, Object?> map) =>
      CustomerLedgerEntry(
        id: map['id'] as String,
        shopId: map['shop_id'] as String,
        customerId: map['customer_id'] as String,
        entryType: map['entry_type'] as String,
        amountPaise: map['amount_paise'] as int,
        refType: map['ref_type'] as String,
        refId: map['ref_id'] as String,
        notes: map['notes'] as String?,
        eventTime: DateTime.parse(map['event_time'] as String),
      );
}
