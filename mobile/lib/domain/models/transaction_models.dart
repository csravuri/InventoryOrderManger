import 'dart:convert';

import '../use_cases/pricing_engine.dart';

class SaleRecord {
  const SaleRecord({
    required this.id,
    required this.shopId,
    required this.orderNo,
    required this.subtotalPaise,
    required this.discountPaise,
    required this.finalTotalPaise,
    required this.collectedPaise,
    required this.status,
    required this.saleTime,
    required this.lines,
    this.customerId,
    this.customerNameSnapshot,
    this.notes,
    this.deviceId,
  });

  final String id;
  final String shopId;
  final String orderNo;
  final String? customerId;
  final String? customerNameSnapshot;
  final int subtotalPaise;
  final int discountPaise;
  final int finalTotalPaise;
  final int collectedPaise;
  final String? notes;
  final String status; // 'completed' | 'reversed'
  final String? deviceId;
  final DateTime saleTime;
  final List<SaleLineRecord> lines;

  bool get isReversed => status == 'reversed';
  int get balanceDeltaPaise => finalTotalPaise - collectedPaise;
}

class SaleLineRecord {
  const SaleLineRecord({
    required this.id,
    required this.saleId,
    required this.itemId,
    required this.itemNameSnapshot,
    required this.skuCodeSnapshot,
    required this.uomId,
    required this.uomCodeSnapshot,
    required this.enteredQty,
    required this.conversionFactorSnapshot,
    required this.baseQty,
    required this.calculatedPaise,
    required this.lineDiscountPaise,
    required this.finalLinePaise,
    required this.isManualPrice,
    required this.breakdown,
  });

  final String id;
  final String saleId;
  final String itemId;
  final String itemNameSnapshot;
  final String skuCodeSnapshot;
  final String uomId;
  final String uomCodeSnapshot;
  final int enteredQty;
  final int conversionFactorSnapshot;
  final int baseQty;
  final int calculatedPaise;
  final int lineDiscountPaise;
  final int finalLinePaise;
  final bool isManualPrice;
  final List<PriceBreakdownLine> breakdown;

  factory SaleLineRecord.fromMap(Map<String, Object?> map) {
    final rawBreakdown = map['pricing_breakdown_json'] as String? ?? '[]';
    final decoded = jsonDecode(rawBreakdown) as List<dynamic>;
    return SaleLineRecord(
      id: map['id'] as String,
      saleId: map['sale_id'] as String,
      itemId: map['item_id'] as String,
      itemNameSnapshot: map['item_name_snapshot'] as String,
      skuCodeSnapshot: map['sku_code_snapshot'] as String,
      uomId: map['uom_id'] as String,
      uomCodeSnapshot: map['uom_code_snapshot'] as String,
      enteredQty: map['entered_qty'] as int,
      conversionFactorSnapshot: map['conversion_factor_snapshot'] as int,
      baseQty: map['base_qty'] as int,
      calculatedPaise: map['calculated_paise'] as int,
      lineDiscountPaise: map['line_discount_paise'] as int? ?? 0,
      finalLinePaise: map['final_line_paise'] as int,
      isManualPrice: (map['is_manual_price'] as int? ?? 0) == 1,
      breakdown: decoded
          .map((e) => PriceBreakdownLine.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class PurchaseRecord {
  const PurchaseRecord({
    required this.id,
    required this.purchaseNo,
    required this.totalCostPaise,
    required this.status,
    required this.purchaseTime,
    this.supplierName,
    this.supplierRef,
    this.notes,
    this.lines = const [],
  });

  final String id;
  final String purchaseNo;
  final String? supplierName;
  final String? supplierRef;
  final String? notes;
  final int totalCostPaise;
  final String status;
  final DateTime purchaseTime;
  final List<PurchaseLineRecord> lines;
}

class PurchaseLineRecord {
  const PurchaseLineRecord({
    required this.itemNameSnapshot,
    required this.uomCodeSnapshot,
    required this.enteredQty,
    required this.baseQty,
    required this.lineCostPaise,
  });

  final String itemNameSnapshot;
  final String uomCodeSnapshot;
  final int enteredQty;
  final int baseQty;
  final int lineCostPaise;
}

class StockAuditRecord {
  const StockAuditRecord({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.systemQtyBase,
    required this.countedQtyBase,
    required this.diffQtyBase,
    required this.auditTime,
    this.reason,
  });

  final String id;
  final String itemId;
  final String itemName;
  final int systemQtyBase;
  final int countedQtyBase;
  final int diffQtyBase;
  final String? reason;
  final DateTime auditTime;
}

class ReportSummary {
  const ReportSummary({
    required this.salesCount,
    required this.grossSalesPaise,
    required this.discountPaise,
    required this.netSalesPaise,
    required this.saleCollectedPaise,
    required this.standaloneCollectedPaise,
    required this.totalOutstandingPaise,
    required this.totalAdvancePaise,
    required this.negativeStockCount,
    required this.estimatedStockValuationPaise,
  });

  final int salesCount;
  final int grossSalesPaise;
  final int discountPaise;
  final int netSalesPaise;
  final int saleCollectedPaise;
  final int standaloneCollectedPaise;
  final int totalOutstandingPaise;
  final int totalAdvancePaise;
  final int negativeStockCount;
  final int estimatedStockValuationPaise;

  int get totalCollectedPaise => saleCollectedPaise + standaloneCollectedPaise;
}
