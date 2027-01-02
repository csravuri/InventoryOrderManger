import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_constants.dart';
import '../../core/formatters.dart';
import '../../domain/models/customer_models.dart';
import '../../domain/models/item_models.dart';
import '../../domain/models/shop_models.dart';
import '../../domain/models/transaction_models.dart';
import '../../domain/use_cases/pricing_engine.dart';
import '../services/api_client.dart';
import '../services/local_db.dart';

const _uuid = Uuid();

class SaleDraftLineInput {
  SaleDraftLineInput({
    required this.itemSummary,
    required this.uom,
    required this.conversionFactor,
    required this.enteredQty,
    required this.calculatedPaise,
    required this.finalLinePaise,
    required this.isManualPrice,
    required this.breakdown,
  });

  final ItemSummary itemSummary;
  final Uom uom;
  final int conversionFactor;
  final int enteredQty;
  final int calculatedPaise;
  final int finalLinePaise;
  final bool isManualPrice;
  final List<PriceBreakdownLine> breakdown;

  int get baseQty => enteredQty * conversionFactor;
}

class PurchaseDraftLineInput {
  PurchaseDraftLineInput({
    required this.itemSummary,
    required this.uom,
    required this.conversionFactor,
    required this.enteredQty,
    required this.lineCostPaise,
  });

  final ItemSummary itemSummary;
  final Uom uom;
  final int conversionFactor;
  final int enteredQty;
  final int lineCostPaise;

  int get baseQty => enteredQty * conversionFactor;
  int get unitCostPaise => enteredQty == 0 ? 0 : (lineCostPaise ~/ enteredQty);
}

class SyncQueueItem {
  const SyncQueueItem({
    required this.eventId,
    required this.eventType,
    required this.status,
    required this.retryCount,
    required this.createdAt,
    this.lastError,
  });

  final String eventId;
  final String eventType;
  final String status;
  final int retryCount;
  final String? lastError;
  final String createdAt;
}

class ShopRepository {
  ShopRepository({required this.localDb});

  static const demoShopAId = '11111111-1111-4111-8111-111111111101';
  static const demoShopBId = '11111111-1111-4111-8111-111111111102';
  static const demoShopIds = <String>{demoShopAId, demoShopBId};

  static bool isDemoShopId(String? id) => id != null && demoShopIds.contains(id);

  final LocalDb localDb;

  Future<void> saveShops(List<Shop> shops) async {
    final db = await localDb.db;
    final batch = db.batch();
    for (final s in shops) {
      batch.insert(
        'shops',
        s.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<Shop>> getShops({bool includeDemo = false}) async {
    final db = await localDb.db;
    final rows = await db.query('shops', where: 'is_active = 1', orderBy: 'name');
    final all = rows.map(Shop.fromMap).toList();
    if (includeDemo) return all;
    return all.where((s) => !demoShopIds.contains(s.id)).toList();
  }

  /// Removes all seeded demo shops and their associated local rows so a real
  /// signed-in user never sees demo data.
  Future<void> clearDemoData() => deleteLocalShops(demoShopIds.toList());

  /// Deletes cached local data for the given shop IDs (e.g. after soft-delete).
  Future<void> deleteLocalShops(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await localDb.db;
    final placeholders = List.filled(ids.length, '?').join(',');
    const shopTables = [
      'sync_queue',
      'stock_audits',
      'customer_ledger',
      'payments',
      'sale_lines',
      'sales',
      'purchase_lines',
      'purchases',
      'stock_movements',
      'sku_stock',
      'customers',
      'item_price_packs',
      'item_uom_conversions',
      'items',
      'uoms',
    ];
    await db.transaction((tx) async {
      for (final table in shopTables) {
        await tx.delete(table, where: 'shop_id IN ($placeholders)', whereArgs: ids);
      }
      await tx.delete('shops', where: 'id IN ($placeholders)', whereArgs: ids);
    });
  }

  /// Replaces cached real shops with the server's authoritative list while
  /// keeping any local shop that still has unsynced events in `sync_queue`.
  Future<void> syncCachedShopList(List<Shop> remoteShops) async {
    final db = await localDb.db;
    final remoteIds = remoteShops.map((s) => s.id).toSet();
    await db.transaction((tx) async {
      for (final s in remoteShops) {
        await tx.insert(
          'shops',
          s.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      final existing = await tx.query('shops', columns: ['id']);
      for (final row in existing) {
        final id = row['id'] as String;
        if (demoShopIds.contains(id) || remoteIds.contains(id)) continue;
        final pending = await tx.rawQuery(
          "SELECT COUNT(*) AS cnt FROM sync_queue WHERE shop_id = ? AND status != 'synced'",
          [id],
        );
        if (((pending.first['cnt'] as int?) ?? 0) == 0) {
          await tx.delete('shops', where: 'id = ?', whereArgs: [id]);
        }
      }
    });
  }

  Future<void> _enqueue(
    DatabaseExecutor tx, {
    required String shopId,
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    await tx.insert('sync_queue', {
      'event_id': _uuid.v4(),
      'shop_id': shopId,
      'event_type': eventType,
      'payload_json': jsonEncode(payload),
      'status': 'pending',
      'retry_count': 0,
      'last_error': null,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<void> _reconcileLocalStock(
    DatabaseExecutor tx, {
    required String shopId,
    required String itemId,
  }) async {
    final res = await tx.rawQuery(
      'SELECT COALESCE(SUM(qty_delta_base), 0) AS total FROM stock_movements WHERE shop_id = ? AND item_id = ?',
      [shopId, itemId],
    );
    final total = (res.first['total'] as int?) ?? 0;
    await tx.insert(
      'sku_stock',
      {
        'shop_id': shopId,
        'item_id': itemId,
        'qty_base': total,
        'version': DateTime.now().millisecondsSinceEpoch,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ---------------------------------------------------------------------------
  // UOMs
  // ---------------------------------------------------------------------------
  Future<List<Uom>> getUoms(String shopId) async {
    final db = await localDb.db;
    final rows = await db.query(
      'uoms',
      where: 'shop_id = ? AND is_active = 1',
      whereArgs: [shopId],
      orderBy: 'code',
    );
    return rows.map(Uom.fromMap).toList();
  }

  Future<void> seedDefaultUomsIfEmpty(String shopId, {bool queue = true}) async {
    final existing = await getUoms(shopId);
    if (existing.isNotEmpty) return;
    const defaults = [
      ('PCS', 'Piece'),
      ('DOZ', 'Dozen'),
      ('PKT', 'Packet'),
      ('BOX', 'Box'),
      ('SET', 'Set'),
      ('KG', 'Kilogram'),
      ('GM', 'Gram'),
      ('MTR', 'Meter'),
      ('ROLL', 'Roll'),
    ];
    for (final (code, name) in defaults) {
      await upsertUom(
        Uom(id: _uuid.v4(), shopId: shopId, code: code, name: name),
        queue: queue,
      );
    }
  }

  Future<void> saveUoms(List<Uom> uoms) async {
    if (uoms.isEmpty) return;
    final db = await localDb.db;
    final byShop = <String, List<Map<String, dynamic>>>{};
    for (final u in uoms) {
      byShop.putIfAbsent(u.shopId, () => []).add({
        'id': u.id,
        'shop_id': u.shopId,
        'code': u.code,
        'name': u.name,
        'is_active': u.isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    await db.transaction((tx) async {
      for (final entry in byShop.entries) {
        await _reconcileUomsFromServer(tx, entry.key, entry.value);
      }
    });
  }

  /// Aligns local UOM IDs with canonical server UOM IDs matched by (shop_id, code).
  /// Also remaps any local items, packs, lines, and queued sync payloads that
  /// previously referenced a locally generated random UOM UUID.
  Future<void> _reconcileUomsFromServer(
    DatabaseExecutor tx,
    String shopId,
    List<dynamic> serverUoms,
  ) async {
    if (serverUoms.isEmpty) return;

    final serverIdByCode = <String, String>{};
    for (final raw in serverUoms) {
      final r = raw as Map<String, dynamic>;
      final code = (r['code'] as String?)?.toUpperCase();
      final id = r['id'] as String?;
      if (code != null && id != null) {
        serverIdByCode[code] = id;
      }
    }

    final localRows = await tx.query(
      'uoms',
      where: 'shop_id = ?',
      whereArgs: [shopId],
    );
    final remap = <String, String>{};
    for (final row in localRows) {
      final localId = row['id'] as String;
      final code = (row['code'] as String).toUpperCase();
      final serverId = serverIdByCode[code];
      if (serverId != null && serverId != localId) {
        remap[localId] = serverId;
      }
    }

    // Also inspect queued UOM_UPSERT events (including already-synced ones!)
    // so stale local UOM UUIDs that were deleted locally earlier still get remapped
    // inside stuck ITEM_UPSERT / PRICE_PACK_UPSERT / SALE_POST payloads.
    final allUomEvents = await tx.query(
      'sync_queue',
      where: "shop_id = ? AND event_type = 'UOM_UPSERT'",
      whereArgs: [shopId],
    );
    for (final q in allUomEvents) {
      final decoded = jsonDecode(q['payload_json'] as String) as Map<String, dynamic>;
      final localId = decoded['id'] as String?;
      final code = (decoded['code'] as String?)?.toUpperCase();
      final serverId = code != null ? serverIdByCode[code] : null;
      if (localId != null && serverId != null && serverId != localId) {
        remap[localId] = serverId;
      }
    }

    if (remap.isNotEmpty) {
      for (final entry in remap.entries) {
        final oldId = entry.key;
        final newId = entry.value;
        await tx.update(
          'items',
          {'base_uom_id': newId},
          where: 'shop_id = ? AND base_uom_id = ?',
          whereArgs: [shopId, oldId],
        );
        await tx.update(
          'item_uom_conversions',
          {'uom_id': newId},
          where: 'shop_id = ? AND uom_id = ?',
          whereArgs: [shopId, oldId],
        );
        await tx.update(
          'item_price_packs',
          {'uom_id': newId},
          where: 'shop_id = ? AND uom_id = ?',
          whereArgs: [shopId, oldId],
        );
        await tx.update(
          'purchase_lines',
          {'uom_id': newId},
          where: 'shop_id = ? AND uom_id = ?',
          whereArgs: [shopId, oldId],
        );
        await tx.update(
          'sale_lines',
          {'uom_id': newId},
          where: 'shop_id = ? AND uom_id = ?',
          whereArgs: [shopId, oldId],
        );
        await tx.delete(
          'uoms',
          where: 'id = ?',
          whereArgs: [oldId],
        );
      }
    }

    final queuedRows = await tx.query(
      'sync_queue',
      where: "shop_id = ? AND status != 'synced'",
      whereArgs: [shopId],
    );
    for (final q in queuedRows) {
      final eventId = q['event_id'] as String;
      final eventType = q['event_type'] as String;
      var payloadJson = q['payload_json'] as String;

      if (eventType == 'UOM_UPSERT') {
        final decoded = jsonDecode(payloadJson) as Map<String, dynamic>;
        final code = (decoded['code'] as String?)?.toUpperCase();
        if (code != null && serverIdByCode.containsKey(code)) {
          await tx.update(
            'sync_queue',
            {'status': 'synced', 'last_error': null},
            where: 'event_id = ?',
            whereArgs: [eventId],
          );
          continue;
        }
      }

      var changed = false;
      for (final entry in remap.entries) {
        if (payloadJson.contains(entry.key)) {
          payloadJson = payloadJson.replaceAll(entry.key, entry.value);
          changed = true;
        }
      }
      if (changed) {
        await tx.update(
          'sync_queue',
          {
            'payload_json': payloadJson,
            'status': 'pending',
            'last_error': null,
          },
          where: 'event_id = ?',
          whereArgs: [eventId],
        );
      }
    }

    for (final raw in serverUoms) {
      final r = raw as Map<String, dynamic>;
      final isActiveVal = r['is_active'];
      final isActiveInt = isActiveVal is bool ? (isActiveVal ? 1 : 0) : (isActiveVal as int? ?? 1);
      await tx.insert(
        'uoms',
        {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'code': r['code'],
          'name': r['name'],
          'is_active': isActiveInt,
          'updated_at': r['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> upsertUom(Uom uom, {bool queue = true}) async {
    final db = await localDb.db;
    await db.transaction((tx) async {
      await tx.insert(
        'uoms',
        uom.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (queue) {
        await _enqueue(tx, shopId: uom.shopId, eventType: 'UOM_UPSERT', payload: {
          'id': uom.id,
          'code': uom.code,
          'name': uom.name,
          'isActive': uom.isActive,
        });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Items, Conversions, Price Packs
  // ---------------------------------------------------------------------------
  Future<List<ItemSummary>> getItemSummaries(
    String shopId, {
    bool includeInactive = false,
  }) async {
    final db = await localDb.db;
    final uomRows = await db.query('uoms', where: 'shop_id = ?', whereArgs: [shopId]);
    final uomCodeById = {
      for (final r in uomRows) r['id'] as String: r['code'] as String,
    };

    final itemRows = await db.query(
      'items',
      where: includeInactive ? 'shop_id = ?' : 'shop_id = ? AND is_active = 1',
      whereArgs: [shopId],
      orderBy: 'LOWER(name)',
    );
    final stockRows = await db.query('sku_stock', where: 'shop_id = ?', whereArgs: [shopId]);
    final stockByItem = {
      for (final r in stockRows) r['item_id'] as String: r['qty_base'] as int,
    };

    final packRows = await db.query(
      'item_price_packs',
      where: "shop_id = ? AND status = 'active'",
      whereArgs: [shopId],
      orderBy: 'base_qty ASC',
    );
    final packsByItem = <String, List<PricePack>>{};
    for (final r in packRows) {
      final pack = PricePack.fromMap(r);
      packsByItem.putIfAbsent(pack.itemId, () => []).add(pack);
    }

    final convRows = await db.query(
      'item_uom_conversions',
      where: 'shop_id = ? AND is_active = 1',
      whereArgs: [shopId],
    );
    final convByItem = <String, List<ItemUomConversion>>{};
    for (final r in convRows) {
      final conv = ItemUomConversion.fromMap(r);
      convByItem.putIfAbsent(conv.itemId, () => []).add(conv);
    }

    return itemRows.map((r) {
      final item = Item.fromMap(r);
      return ItemSummary(
        item: item,
        baseUomCode: uomCodeById[item.baseUomId] ?? 'UNIT',
        stockBase: stockByItem[item.id] ?? 0,
        pricePacks: packsByItem[item.id] ?? const [],
        conversions: convByItem[item.id] ?? const [],
      );
    }).toList();
  }

  Future<void> saveItemWithConfig({
    required Item item,
    required List<ItemUomConversion> conversions,
    required List<PricePack> pricePacks,
    int? initialStockOverride,
    int? previousStockBase,
    String? deviceId,
    bool queue = true,
  }) async {
    final db = await localDb.db;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((tx) async {
      final uomRows = await tx.query('uoms', where: 'shop_id = ?', whereArgs: [item.shopId]);
      final uomCodeById = {
        for (final r in uomRows) r['id'] as String: r['code'] as String,
      };
      await tx.insert(
        'items',
        item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (queue) {
        await _enqueue(tx, shopId: item.shopId, eventType: 'ITEM_UPSERT', payload: {
          'id': item.id,
          'skuCode': item.skuCode,
          'name': item.name,
          'description': item.description,
          'baseUomId': item.baseUomId,
          if (uomCodeById[item.baseUomId] != null)
            'baseUomCode': uomCodeById[item.baseUomId],
          'imagePath': item.imagePath,
          'isActive': item.isActive,
        });
      }

      // Mark previous active conversions & packs superseded/inactive when re-saving.
      final oldConvs = await tx.query(
        'item_uom_conversions',
        where: 'shop_id = ? AND item_id = ? AND is_active = 1',
        whereArgs: [item.shopId, item.id],
      );
      final keepConvIds = conversions.map((c) => c.id).toSet();
      for (final old in oldConvs) {
        final oid = old['id'] as String;
        if (!keepConvIds.contains(oid)) {
          await tx.update(
            'item_uom_conversions',
            {'is_active': 0, 'updated_at': now},
            where: 'id = ?',
            whereArgs: [oid],
          );
          if (queue) {
            final oldUomId = old['uom_id'] as String;
            await _enqueue(
              tx,
              shopId: item.shopId,
              eventType: 'ITEM_CONVERSION_UPSERT',
              payload: {
                'id': oid,
                'itemId': item.id,
                'uomId': oldUomId,
                if (uomCodeById[oldUomId] != null)
                  'uomCode': uomCodeById[oldUomId],
                'factorToBase': old['factor_to_base'],
                'isActive': false,
              },
            );
          }
        }
      }

      for (final conv in conversions) {
        await tx.insert(
          'item_uom_conversions',
          conv.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (queue) {
          await _enqueue(
            tx,
            shopId: item.shopId,
            eventType: 'ITEM_CONVERSION_UPSERT',
            payload: {
              'id': conv.id,
              'itemId': conv.itemId,
              'uomId': conv.uomId,
              if (uomCodeById[conv.uomId] != null)
                'uomCode': uomCodeById[conv.uomId],
              'factorToBase': conv.factorToBase,
              'isActive': conv.isActive,
            },
          );
        }
      }

      final oldPacks = await tx.query(
        'item_price_packs',
        where: "shop_id = ? AND item_id = ? AND status = 'active'",
        whereArgs: [item.shopId, item.id],
      );
      final keepPackIds = pricePacks.map((p) => p.id).toSet();
      for (final old in oldPacks) {
        final oid = old['id'] as String;
        if (!keepPackIds.contains(oid)) {
          await tx.update(
            'item_price_packs',
            {'status': 'superseded', 'updated_at': now},
            where: 'id = ?',
            whereArgs: [oid],
          );
          if (queue) {
            final oldUomId = old['uom_id'] as String;
            await _enqueue(
              tx,
              shopId: item.shopId,
              eventType: 'PRICE_PACK_UPSERT',
              payload: {
                'id': oid,
                'itemId': item.id,
                'uomId': oldUomId,
                if (uomCodeById[oldUomId] != null)
                  'uomCode': uomCodeById[oldUomId],
                'packQty': old['pack_qty'],
                'baseQty': old['base_qty'],
                'pricePaise': old['price_paise'],
                'status': 'superseded',
              },
            );
          }
        }
      }

      for (final pack in pricePacks) {
        await tx.insert(
          'item_price_packs',
          pack.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (queue) {
          await _enqueue(
            tx,
            shopId: item.shopId,
            eventType: 'PRICE_PACK_UPSERT',
            payload: {
              'id': pack.id,
              'itemId': pack.itemId,
              'uomId': pack.uomId,
              if (uomCodeById[pack.uomId] != null)
                'uomCode': uomCodeById[pack.uomId],
              'packQty': pack.packQty,
              'baseQty': pack.baseQty,
              'pricePaise': pack.pricePaise,
              'status': pack.status,
            },
          );
        }
      }

      // Opening/reactivation stock always records an auditable stock adjustment movement.
      if (initialStockOverride != null) {
        final prev = previousStockBase ?? 0;
        final diff = initialStockOverride - prev;
        if (diff != 0) {
          final auditId = _uuid.v4();
          final movementId = _uuid.v4();
          await tx.insert('stock_audits', {
            'id': auditId,
            'shop_id': item.shopId,
            'item_id': item.id,
            'system_qty_base': prev,
            'counted_qty_base': initialStockOverride,
            'diff_qty_base': diff,
            'reason': 'Opening / reactivation count',
            'device_id': deviceId ?? 'local',
            'audit_time': now,
          });
          await tx.insert('stock_movements', {
            'id': movementId,
            'shop_id': item.shopId,
            'item_id': item.id,
            'qty_delta_base': diff,
            'movement_type': diff > 0 ? 'STOCK_ADJUSTMENT_IN' : 'STOCK_ADJUSTMENT_OUT',
            'ref_type': 'stock_audit',
            'ref_id': auditId,
            'note': 'Opening / reactivation count',
            'device_id': deviceId ?? 'local',
            'event_time': now,
          });
          await _reconcileLocalStock(tx, shopId: item.shopId, itemId: item.id);
          if (queue) {
            await _enqueue(
              tx,
              shopId: item.shopId,
              eventType: 'STOCK_AUDIT_POST',
              payload: {
                'id': auditId,
                'movementId': movementId,
                'itemId': item.id,
                'systemQtyBase': prev,
                'countedQtyBase': initialStockOverride,
                'diffQtyBase': diff,
                'reason': 'Opening / reactivation count',
                'auditTime': now,
              },
            );
          }
        }
      }
    });
  }

  Future<String> generateNextSkuCode(String shopId) async {
    final db = await localDb.db;
    final res = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM items WHERE shop_id = ?',
      [shopId],
    );
    final next = ((res.first['cnt'] as int?) ?? 0) + 1;
    return 'SKU-${next.toString().padLeft(4, '0')}';
  }

  // ---------------------------------------------------------------------------
  // Customers & Ledger
  // ---------------------------------------------------------------------------
  Future<List<CustomerSummary>> getCustomerSummaries(String shopId) async {
    final db = await localDb.db;
    final rows = await db.query(
      'customers',
      where: 'shop_id = ? AND is_active = 1',
      whereArgs: [shopId],
      orderBy: 'LOWER(name)',
    );
    final ledgerRows = await db.rawQuery(
      'SELECT customer_id, COALESCE(SUM(amount_paise), 0) AS bal FROM customer_ledger WHERE shop_id = ? GROUP BY customer_id',
      [shopId],
    );
    final balanceMap = {
      for (final r in ledgerRows)
        r['customer_id'] as String: (r['bal'] as int?) ?? 0,
    };
    return rows.map((r) {
      final c = Customer.fromMap(r);
      return CustomerSummary(
        customer: c,
        netBalancePaise: balanceMap[c.id] ?? 0,
      );
    }).toList();
  }

  Future<void> upsertCustomer(Customer customer, {bool queue = true}) async {
    final db = await localDb.db;
    await db.transaction((tx) async {
      await tx.insert(
        'customers',
        customer.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      if (queue) {
        await _enqueue(
          tx,
          shopId: customer.shopId,
          eventType: 'CUSTOMER_UPSERT',
          payload: {
            'id': customer.id,
            'name': customer.name,
            'phone': customer.phone,
            'address': customer.address,
            'notes': customer.notes,
            'isActive': customer.isActive,
          },
        );
      }
    });
  }

  Future<List<CustomerLedgerEntry>> getCustomerLedger({
    required String shopId,
    required String customerId,
  }) async {
    final db = await localDb.db;
    final rows = await db.query(
      'customer_ledger',
      where: 'shop_id = ? AND customer_id = ?',
      whereArgs: [shopId, customerId],
      orderBy: 'event_time DESC',
    );
    return rows.map(CustomerLedgerEntry.fromMap).toList();
  }

  Future<void> postCustomerPayment({
    required String shopId,
    required String customerId,
    required int amountPaise,
    required String deviceId,
    String? method,
    String? notes,
    bool queue = true,
  }) async {
    final db = await localDb.db;
    final paymentId = _uuid.v4();
    final ledgerId = _uuid.v4();
    final now = DateTime.now().toUtc().toIso8601String();

    await db.transaction((tx) async {
      await tx.insert('payments', {
        'id': paymentId,
        'shop_id': shopId,
        'customer_id': customerId,
        'amount_paise': amountPaise,
        'method': method,
        'notes': notes,
        'status': 'posted',
        'device_id': deviceId,
        'payment_time': now,
      });
      await tx.insert('customer_ledger', {
        'id': ledgerId,
        'shop_id': shopId,
        'customer_id': customerId,
        'entry_type': 'PAYMENT',
        'amount_paise': -amountPaise,
        'ref_type': 'payment',
        'ref_id': paymentId,
        'notes': notes ?? 'Customer payment',
        'device_id': deviceId,
        'event_time': now,
      });
      if (queue) {
        await _enqueue(tx, shopId: shopId, eventType: 'PAYMENT_POST', payload: {
          'id': paymentId,
          'ledgerId': ledgerId,
          'customerId': customerId,
          'amountPaise': amountPaise,
          'method': method,
          'notes': notes,
          'paymentTime': now,
        });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Sales
  // ---------------------------------------------------------------------------
  Future<SaleRecord> postSale({
    required Shop shop,
    required String deviceId,
    required List<SaleDraftLineInput> lines,
    required int discountPaise,
    required int collectedPaise,
    Customer? customer,
    String? customerNameOverride,
    String? notes,
    bool queue = true,
  }) async {
    final trimmedOverride = customerNameOverride?.trim();
    final customerNameSnapshot = customer?.name ??
        ((trimmedOverride != null && trimmedOverride.isNotEmpty)
            ? trimmedOverride
            : null);
    final db = await localDb.db;
    final saleId = _uuid.v4();
    final nowDt = DateTime.now().toUtc();
    final nowIso = nowDt.toIso8601String();
    final subtotalPaise = lines.fold<int>(0, (sum, l) => sum + l.finalLinePaise);
    final finalTotalPaise = subtotalPaise - discountPaise;

    final cntRes = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sales WHERE shop_id = ?',
      [shop.id],
    );
    final seq = ((cntRes.first['cnt'] as int?) ?? 0) + 1;
    final deviceShort = deviceId.replaceAll('-', '').substring(0, 4).toUpperCase();
    final orderNo = generateDocNumber(
      prefix: 'S',
      shopCode: shop.code,
      deviceShort: deviceShort,
      seq: seq,
      when: nowDt,
    );

    final dueLedgerId = customer != null ? _uuid.v4() : null;
    final paymentLedgerId =
        customer != null && collectedPaise > 0 ? _uuid.v4() : null;

    final payloadLines = <Map<String, dynamic>>[];
    final saleLineRecords = <SaleLineRecord>[];

    await db.transaction((tx) async {
      await tx.insert('sales', {
        'id': saleId,
        'shop_id': shop.id,
        'order_no': orderNo,
        'customer_id': customer?.id,
        'customer_name_snapshot': customerNameSnapshot,
        'subtotal_paise': subtotalPaise,
        'discount_paise': discountPaise,
        'final_total_paise': finalTotalPaise,
        'collected_paise': collectedPaise,
        'notes': notes,
        'status': 'completed',
        'device_id': deviceId,
        'sale_time': nowIso,
      });

      for (final line in lines) {
        final lineId = _uuid.v4();
        final movementId = _uuid.v4();
        final breakdownJson = line.breakdown.map((b) => b.toJson()).toList();

        await tx.insert('sale_lines', {
          'id': lineId,
          'shop_id': shop.id,
          'sale_id': saleId,
          'item_id': line.itemSummary.item.id,
          'item_name_snapshot': line.itemSummary.item.name,
          'sku_code_snapshot': line.itemSummary.item.skuCode,
          'uom_id': line.uom.id,
          'uom_code_snapshot': line.uom.code,
          'entered_qty': line.enteredQty,
          'conversion_factor_snapshot': line.conversionFactor,
          'base_qty': line.baseQty,
          'calculated_paise': line.calculatedPaise,
          'line_discount_paise': 0,
          'final_line_paise': line.finalLinePaise,
          'is_manual_price': line.isManualPrice ? 1 : 0,
          'pricing_breakdown_json': jsonEncode(breakdownJson),
        });

        await tx.insert('stock_movements', {
          'id': movementId,
          'shop_id': shop.id,
          'item_id': line.itemSummary.item.id,
          'qty_delta_base': -line.baseQty,
          'movement_type': 'SALE_OUT',
          'ref_type': 'sale',
          'ref_id': saleId,
          'note': orderNo,
          'device_id': deviceId,
          'event_time': nowIso,
        });

        await _reconcileLocalStock(
          tx,
          shopId: shop.id,
          itemId: line.itemSummary.item.id,
        );

        payloadLines.add({
          'id': lineId,
          'movementId': movementId,
          'itemId': line.itemSummary.item.id,
          'itemNameSnapshot': line.itemSummary.item.name,
          'skuCodeSnapshot': line.itemSummary.item.skuCode,
          'uomId': line.uom.id,
          'uomCodeSnapshot': line.uom.code,
          'enteredQty': line.enteredQty,
          'conversionFactorSnapshot': line.conversionFactor,
          'baseQty': line.baseQty,
          'calculatedPaise': line.calculatedPaise,
          'lineDiscountPaise': 0,
          'finalLinePaise': line.finalLinePaise,
          'isManualPrice': line.isManualPrice,
          'pricingBreakdown': breakdownJson,
        });

        saleLineRecords.add(
          SaleLineRecord(
            id: lineId,
            saleId: saleId,
            itemId: line.itemSummary.item.id,
            itemNameSnapshot: line.itemSummary.item.name,
            skuCodeSnapshot: line.itemSummary.item.skuCode,
            uomId: line.uom.id,
            uomCodeSnapshot: line.uom.code,
            enteredQty: line.enteredQty,
            conversionFactorSnapshot: line.conversionFactor,
            baseQty: line.baseQty,
            calculatedPaise: line.calculatedPaise,
            lineDiscountPaise: 0,
            finalLinePaise: line.finalLinePaise,
            isManualPrice: line.isManualPrice,
            breakdown: line.breakdown,
          ),
        );
      }

      if (customer != null && dueLedgerId != null) {
        await tx.insert('customer_ledger', {
          'id': dueLedgerId,
          'shop_id': shop.id,
          'customer_id': customer.id,
          'entry_type': 'SALE_DUE',
          'amount_paise': finalTotalPaise,
          'ref_type': 'sale',
          'ref_id': saleId,
          'notes': orderNo,
          'device_id': deviceId,
          'event_time': nowIso,
        });
        if (paymentLedgerId != null) {
          await tx.insert('customer_ledger', {
            'id': paymentLedgerId,
            'shop_id': shop.id,
            'customer_id': customer.id,
            'entry_type': 'PAYMENT',
            'amount_paise': -collectedPaise,
            'ref_type': 'sale',
            'ref_id': saleId,
            'notes': 'Collected for $orderNo',
            'device_id': deviceId,
            'event_time': nowIso,
          });
        }
      }

      if (queue) {
        await _enqueue(tx, shopId: shop.id, eventType: 'SALE_POST', payload: {
          'id': saleId,
          'orderNo': orderNo,
          'customerId': customer?.id,
          'customerNameSnapshot': customerNameSnapshot,
          'subtotalPaise': subtotalPaise,
          'discountPaise': discountPaise,
          'finalTotalPaise': finalTotalPaise,
          'collectedPaise': collectedPaise,
          'notes': notes,
          'saleTime': nowIso,
          'dueLedgerId': dueLedgerId,
          'paymentLedgerId': paymentLedgerId,
          'lines': payloadLines,
        });
      }
    });

    return SaleRecord(
      id: saleId,
      shopId: shop.id,
      orderNo: orderNo,
      customerId: customer?.id,
      customerNameSnapshot: customerNameSnapshot,
      subtotalPaise: subtotalPaise,
      discountPaise: discountPaise,
      finalTotalPaise: finalTotalPaise,
      collectedPaise: collectedPaise,
      notes: notes,
      status: 'completed',
      deviceId: deviceId,
      saleTime: nowDt,
      lines: saleLineRecords,
    );
  }

  Future<List<SaleRecord>> getSales(String shopId, {String? query}) async {
    final db = await localDb.db;
    final rows = await db.query(
      'sales',
      where: 'shop_id = ?',
      whereArgs: [shopId],
      orderBy: 'sale_time DESC',
      limit: 200,
    );
    final lineRows = await db.query(
      'sale_lines',
      where: 'shop_id = ?',
      whereArgs: [shopId],
    );
    final linesBySale = <String, List<SaleLineRecord>>{};
    for (final r in lineRows) {
      final line = SaleLineRecord.fromMap(r);
      linesBySale.putIfAbsent(line.saleId, () => []).add(line);
    }

    final q = query?.trim().toLowerCase() ?? '';
    return rows.map((r) {
      final saleId = r['id'] as String;
      return SaleRecord(
        id: saleId,
        shopId: r['shop_id'] as String,
        orderNo: r['order_no'] as String,
        customerId: r['customer_id'] as String?,
        customerNameSnapshot: r['customer_name_snapshot'] as String?,
        subtotalPaise: r['subtotal_paise'] as int,
        discountPaise: r['discount_paise'] as int,
        finalTotalPaise: r['final_total_paise'] as int,
        collectedPaise: r['collected_paise'] as int,
        notes: r['notes'] as String?,
        status: r['status'] as String,
        deviceId: r['device_id'] as String?,
        saleTime: DateTime.parse(r['sale_time'] as String),
        lines: linesBySale[saleId] ?? const [],
      );
    }).where((s) {
      if (q.isEmpty) return true;
      return s.orderNo.toLowerCase().contains(q) ||
          (s.customerNameSnapshot?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  Future<void> reverseSale({
    required String shopId,
    required String saleId,
    required String deviceId,
    String? reason,
    bool queue = true,
  }) async {
    final db = await localDb.db;
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((tx) async {
      final existing = await tx.query(
        'sales',
        where: 'id = ? AND shop_id = ?',
        whereArgs: [saleId, shopId],
      );
      if (existing.isEmpty || existing.first['status'] == 'reversed') return;

      await tx.update(
        'sales',
        {'status': 'reversed'},
        where: 'id = ? AND shop_id = ?',
        whereArgs: [saleId, shopId],
      );

      final movements = await tx.query(
        'stock_movements',
        where: "shop_id = ? AND ref_type = 'sale' AND ref_id = ?",
        whereArgs: [shopId, saleId],
      );
      for (final m in movements) {
        final revDelta = -(m['qty_delta_base'] as int);
        await tx.insert('stock_movements', {
          'id': _uuid.v4(),
          'shop_id': shopId,
          'item_id': m['item_id'],
          'qty_delta_base': revDelta,
          'movement_type': revDelta >= 0 ? 'REVERSAL_IN' : 'REVERSAL_OUT',
          'ref_type': 'sale_reversal',
          'ref_id': saleId,
          'note': reason ?? 'Sale reversed',
          'device_id': deviceId,
          'event_time': nowIso,
        });
        await _reconcileLocalStock(
          tx,
          shopId: shopId,
          itemId: m['item_id'] as String,
        );
      }

      final ledgers = await tx.query(
        'customer_ledger',
        where: "shop_id = ? AND ref_type = 'sale' AND ref_id = ?",
        whereArgs: [shopId, saleId],
      );
      for (final l in ledgers) {
        await tx.insert('customer_ledger', {
          'id': _uuid.v4(),
          'shop_id': shopId,
          'customer_id': l['customer_id'],
          'entry_type': 'REVERSAL',
          'amount_paise': -(l['amount_paise'] as int),
          'ref_type': 'sale_reversal',
          'ref_id': saleId,
          'notes': reason ?? 'Sale reversed',
          'device_id': deviceId,
          'event_time': nowIso,
        });
      }

      if (queue) {
        await _enqueue(tx, shopId: shopId, eventType: 'TX_REVERSE', payload: {
          'txType': 'sale',
          'txId': saleId,
          'reason': reason,
          'reversalTime': nowIso,
        });
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Purchases (Stock-In)
  // ---------------------------------------------------------------------------
  Future<void> postPurchase({
    required Shop shop,
    required String deviceId,
    required List<PurchaseDraftLineInput> lines,
    String? supplierName,
    String? supplierRef,
    String? notes,
    bool queue = true,
  }) async {
    final db = await localDb.db;
    final purchaseId = _uuid.v4();
    final nowDt = DateTime.now().toUtc();
    final nowIso = nowDt.toIso8601String();
    final totalCost = lines.fold<int>(0, (sum, l) => sum + l.lineCostPaise);

    final cntRes = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM purchases WHERE shop_id = ?',
      [shop.id],
    );
    final seq = ((cntRes.first['cnt'] as int?) ?? 0) + 1;
    final deviceShort = deviceId.replaceAll('-', '').substring(0, 4).toUpperCase();
    final purchaseNo = generateDocNumber(
      prefix: 'P',
      shopCode: shop.code,
      deviceShort: deviceShort,
      seq: seq,
      when: nowDt,
    );

    final payloadLines = <Map<String, dynamic>>[];

    await db.transaction((tx) async {
      await tx.insert('purchases', {
        'id': purchaseId,
        'shop_id': shop.id,
        'purchase_no': purchaseNo,
        'supplier_name': supplierName,
        'supplier_ref': supplierRef,
        'notes': notes,
        'total_cost_paise': totalCost,
        'status': 'posted',
        'device_id': deviceId,
        'purchase_time': nowIso,
      });

      for (final line in lines) {
        final lineId = _uuid.v4();
        final movementId = _uuid.v4();

        await tx.insert('purchase_lines', {
          'id': lineId,
          'shop_id': shop.id,
          'purchase_id': purchaseId,
          'item_id': line.itemSummary.item.id,
          'item_name_snapshot': line.itemSummary.item.name,
          'uom_id': line.uom.id,
          'uom_code_snapshot': line.uom.code,
          'entered_qty': line.enteredQty,
          'conversion_factor_snapshot': line.conversionFactor,
          'base_qty': line.baseQty,
          'unit_cost_paise': line.unitCostPaise,
          'line_cost_paise': line.lineCostPaise,
        });

        await tx.insert('stock_movements', {
          'id': movementId,
          'shop_id': shop.id,
          'item_id': line.itemSummary.item.id,
          'qty_delta_base': line.baseQty,
          'movement_type': 'PURCHASE_IN',
          'ref_type': 'purchase',
          'ref_id': purchaseId,
          'note': purchaseNo,
          'device_id': deviceId,
          'event_time': nowIso,
        });

        final unitCostBase = line.baseQty == 0 ? 0 : (line.lineCostPaise / line.baseQty).round();
        await tx.update(
          'items',
          {
            'latest_purchase_cost_paise': unitCostBase,
            'latest_purchase_at': nowIso,
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [line.itemSummary.item.id],
        );

        await _reconcileLocalStock(
          tx,
          shopId: shop.id,
          itemId: line.itemSummary.item.id,
        );

        payloadLines.add({
          'id': lineId,
          'movementId': movementId,
          'itemId': line.itemSummary.item.id,
          'itemNameSnapshot': line.itemSummary.item.name,
          'uomId': line.uom.id,
          'uomCodeSnapshot': line.uom.code,
          'enteredQty': line.enteredQty,
          'conversionFactorSnapshot': line.conversionFactor,
          'baseQty': line.baseQty,
          'unitCostPaise': line.unitCostPaise,
          'lineCostPaise': line.lineCostPaise,
        });
      }

      if (queue) {
        await _enqueue(tx, shopId: shop.id, eventType: 'PURCHASE_POST', payload: {
          'id': purchaseId,
          'purchaseNo': purchaseNo,
          'supplierName': supplierName,
          'supplierRef': supplierRef,
          'notes': notes,
          'purchaseTime': nowIso,
          'lines': payloadLines,
        });
      }
    });
  }

  Future<List<PurchaseRecord>> getPurchases(String shopId) async {
    final db = await localDb.db;
    final rows = await db.query(
      'purchases',
      where: 'shop_id = ?',
      whereArgs: [shopId],
      orderBy: 'purchase_time DESC',
      limit: 100,
    );
    final lineRows = await db.query(
      'purchase_lines',
      where: 'shop_id = ?',
      whereArgs: [shopId],
    );
    final byPurchase = <String, List<PurchaseLineRecord>>{};
    for (final r in lineRows) {
      byPurchase.putIfAbsent(r['purchase_id'] as String, () => []).add(
            PurchaseLineRecord(
              itemNameSnapshot: r['item_name_snapshot'] as String,
              uomCodeSnapshot: r['uom_code_snapshot'] as String,
              enteredQty: r['entered_qty'] as int,
              baseQty: r['base_qty'] as int,
              lineCostPaise: r['line_cost_paise'] as int,
            ),
          );
    }
    return rows.map((r) {
      final pid = r['id'] as String;
      return PurchaseRecord(
        id: pid,
        purchaseNo: r['purchase_no'] as String,
        supplierName: r['supplier_name'] as String?,
        supplierRef: r['supplier_ref'] as String?,
        notes: r['notes'] as String?,
        totalCostPaise: r['total_cost_paise'] as int,
        status: r['status'] as String,
        purchaseTime: DateTime.parse(r['purchase_time'] as String),
        lines: byPurchase[pid] ?? const [],
      );
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Stock Audits
  // ---------------------------------------------------------------------------
  Future<void> postStockAudit({
    required String shopId,
    required String itemId,
    required int systemQtyBase,
    required int countedQtyBase,
    required String deviceId,
    String? reason,
    bool queue = true,
  }) async {
    final db = await localDb.db;
    final auditId = _uuid.v4();
    final movementId = _uuid.v4();
    final diff = countedQtyBase - systemQtyBase;
    final nowIso = DateTime.now().toUtc().toIso8601String();

    await db.transaction((tx) async {
      await tx.insert('stock_audits', {
        'id': auditId,
        'shop_id': shopId,
        'item_id': itemId,
        'system_qty_base': systemQtyBase,
        'counted_qty_base': countedQtyBase,
        'diff_qty_base': diff,
        'reason': reason,
        'device_id': deviceId,
        'audit_time': nowIso,
      });

      if (diff != 0) {
        await tx.insert('stock_movements', {
          'id': movementId,
          'shop_id': shopId,
          'item_id': itemId,
          'qty_delta_base': diff,
          'movement_type':
              diff > 0 ? 'STOCK_ADJUSTMENT_IN' : 'STOCK_ADJUSTMENT_OUT',
          'ref_type': 'stock_audit',
          'ref_id': auditId,
          'note': reason ?? 'Stock audit adjustment',
          'device_id': deviceId,
          'event_time': nowIso,
        });
        await _reconcileLocalStock(tx, shopId: shopId, itemId: itemId);
      }

      if (queue) {
        await _enqueue(
          tx,
          shopId: shopId,
          eventType: 'STOCK_AUDIT_POST',
          payload: {
            'id': auditId,
            'movementId': movementId,
            'itemId': itemId,
            'systemQtyBase': systemQtyBase,
            'countedQtyBase': countedQtyBase,
            'diffQtyBase': diff,
            'reason': reason,
            'auditTime': nowIso,
          },
        );
      }
    });
  }

  Future<List<StockAuditRecord>> getStockAudits(String shopId) async {
    final db = await localDb.db;
    final rows = await db.rawQuery('''
      SELECT a.*, i.name AS item_name
      FROM stock_audits a
      LEFT JOIN items i ON i.id = a.item_id
      WHERE a.shop_id = ?
      ORDER BY a.audit_time DESC
      LIMIT 100
    ''', [shopId]);
    return rows
        .map(
          (r) => StockAuditRecord(
            id: r['id'] as String,
            itemId: r['item_id'] as String,
            itemName: (r['item_name'] as String?) ?? 'Item',
            systemQtyBase: r['system_qty_base'] as int,
            countedQtyBase: r['counted_qty_base'] as int,
            diffQtyBase: r['diff_qty_base'] as int,
            reason: r['reason'] as String?,
            auditTime: DateTime.parse(r['audit_time'] as String),
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // Reports (computed locally so offline always works!)
  // ---------------------------------------------------------------------------
  static bool isTimestampInRange(
    String? iso, {
    required DateTime fromUtc,
    required DateTime toUtc,
  }) {
    if (iso == null || iso.isEmpty) return false;
    final parsed = DateTime.tryParse(iso)?.toUtc();
    if (parsed == null) return false;
    return !parsed.isBefore(fromUtc) && parsed.isBefore(toUtc);
  }

  Future<ReportSummary> getReportSummary({
    required String shopId,
    required DateTime from,
    required DateTime to,
  }) async {
    final db = await localDb.db;
    final fromUtc = from.toUtc();
    final toUtc = to.toUtc();

    final allSales = await db.query(
      'sales',
      where: "shop_id = ? AND status = 'completed'",
      whereArgs: [shopId],
    );
    final sales = allSales.where(
      (s) => isTimestampInRange(
        s['sale_time'] as String?,
        fromUtc: fromUtc,
        toUtc: toUtc,
      ),
    );
    var gross = 0;
    var discount = 0;
    var net = 0;
    var saleCollected = 0;
    var salesCount = 0;
    for (final s in sales) {
      salesCount++;
      gross += s['subtotal_paise'] as int;
      discount += s['discount_paise'] as int;
      net += s['final_total_paise'] as int;
      saleCollected += s['collected_paise'] as int;
    }

    final allPayments = await db.query(
      'payments',
      where: "shop_id = ? AND status = 'posted'",
      whereArgs: [shopId],
    );
    final standaloneCollected = allPayments
        .where(
          (p) => isTimestampInRange(
            p['payment_time'] as String?,
            fromUtc: fromUtc,
            toUtc: toUtc,
          ),
        )
        .fold<int>(0, (sum, p) => sum + (p['amount_paise'] as int));

    final customers = await getCustomerSummaries(shopId);
    final totalOutstanding =
        customers.fold<int>(0, (sum, c) => sum + c.outstandingPaise);
    final totalAdvance =
        customers.fold<int>(0, (sum, c) => sum + c.advancePaise);

    final items = await getItemSummaries(shopId, includeInactive: true);
    var negCount = 0;
    var valuation = 0;
    for (final i in items) {
      if (i.isNegativeStock) negCount++;
      final cost = i.item.latestPurchaseCostPaise ?? 0;
      if (i.stockBase > 0 && cost > 0) {
        valuation += i.stockBase * cost;
      }
    }

    return ReportSummary(
      salesCount: salesCount,
      grossSalesPaise: gross,
      discountPaise: discount,
      netSalesPaise: net,
      saleCollectedPaise: saleCollected,
      standaloneCollectedPaise: standaloneCollected,
      totalOutstandingPaise: totalOutstanding,
      totalAdvancePaise: totalAdvance,
      negativeStockCount: negCount,
      estimatedStockValuationPaise: valuation,
    );
  }

  // ---------------------------------------------------------------------------
  // Sync Queue + Push/Pull
  // ---------------------------------------------------------------------------
  Future<int> getPendingSyncCount(String shopId) async {
    final db = await localDb.db;
    final res = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE shop_id = ? AND status != 'synced'",
      [shopId],
    );
    return (res.first['cnt'] as int?) ?? 0;
  }

  Future<List<SyncQueueItem>> getQueueItems(String shopId) async {
    final db = await localDb.db;
    final rows = await db.query(
      'sync_queue',
      where: 'shop_id = ?',
      whereArgs: [shopId],
      orderBy: 'created_at DESC',
      limit: 100,
    );
    return rows
        .map(
          (r) => SyncQueueItem(
            eventId: r['event_id'] as String,
            eventType: r['event_type'] as String,
            status: r['status'] as String,
            retryCount: r['retry_count'] as int,
            lastError: r['last_error'] as String?,
            createdAt: r['created_at'] as String,
          ),
        )
        .toList();
  }

  Future<String> syncShop({
    required ApiClient apiClient,
    required String shopId,
    required String deviceId,
  }) async {
    final db = await localDb.db;
    final prefs = await SharedPreferences.getInstance();
    final lastKey = AppPrefsKeys.lastSyncFor(shopId);
    final sinceIso = prefs.getString(lastKey);

    // 0. Reconcile server UOM IDs before pushing so items/packs/sales never
    //    fail foreign-key checks against locally generated random UOM UUIDs.
    final dupUoms = await db.rawQuery(
      'SELECT code FROM uoms WHERE shop_id = ? GROUP BY code HAVING COUNT(*) > 1',
      [shopId],
    );
    final errEvents = await db.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE shop_id = ? AND status = 'error' AND (LOWER(COALESCE(last_error, '')) LIKE '%uom%' OR LOWER(COALESCE(last_error, '')) LIKE '%fkey%')",
      [shopId],
    );
    final hasErrorEvents = ((errEvents.first['cnt'] as int?) ?? 0) > 0;
    if (sinceIso == null || dupUoms.isNotEmpty || hasErrorEvents) {
      final prePull = await apiClient.pullChanges(shopId: shopId, uomsOnly: true);
      final preData = prePull['data'] as Map<String, dynamic>? ?? {};
      final preUoms = preData['uoms'] as List<dynamic>? ?? [];
      if (preUoms.isNotEmpty) {
        await db.transaction((tx) async {
          await _reconcileUomsFromServer(tx, shopId, preUoms);
        });
      }
    }

    // 1. Push pending events in order.
    final pendingRows = await db.query(
      'sync_queue',
      where: "shop_id = ? AND status != 'synced'",
      whereArgs: [shopId],
      orderBy: 'created_at ASC',
      limit: 200,
    );

    var appliedCount = 0;
    var errorCount = 0;
    String? firstError;

    if (pendingRows.isNotEmpty) {
      final events = pendingRows
          .map(
            (r) => {
              'eventId': r['event_id'],
              'eventType': r['event_type'],
              'payload': jsonDecode(r['payload_json'] as String),
            },
          )
          .toList();

      final pushResp = await apiClient.pushEvents(
        shopId: shopId,
        deviceId: deviceId,
        events: events,
      );
      final results = (pushResp['results'] as List<dynamic>? ?? []);
      final serverUomRemaps = <String, String>{};
      for (final raw in results) {
        final r = raw as Map<String, dynamic>;
        final eventId = r['eventId'] as String;
        final status = r['status'] as String;
        if (status == 'applied' || status == 'duplicate') {
          appliedCount++;
          final dataMap = r['data'];
          if (dataMap is Map<String, dynamic>) {
            final replacedLocalId = dataMap['replacedLocalId'] as String?;
            final canonicalId = dataMap['id'] as String?;
            if (replacedLocalId != null &&
                canonicalId != null &&
                replacedLocalId != canonicalId) {
              serverUomRemaps[replacedLocalId] = canonicalId;
            }
          }
          await db.update(
            'sync_queue',
            {'status': 'synced', 'last_error': null},
            where: 'event_id = ?',
            whereArgs: [eventId],
          );
        } else {
          errorCount++;
          final errMsg = (r['error'] as String?) ?? 'Unknown error';
          firstError ??= errMsg;
          await db.rawUpdate(
            "UPDATE sync_queue SET status = 'error', retry_count = retry_count + 1, last_error = ? WHERE event_id = ?",
            [errMsg, eventId],
          );
        }
      }
      if (serverUomRemaps.isNotEmpty) {
        await db.transaction((tx) async {
          for (final entry in serverUomRemaps.entries) {
            final oldId = entry.key;
            final newId = entry.value;
            for (final table in ['items', 'item_uom_conversions', 'item_price_packs', 'purchase_lines', 'sale_lines']) {
              final col = table == 'items' ? 'base_uom_id' : 'uom_id';
              await tx.update(
                table,
                {col: newId},
                where: 'shop_id = ? AND $col = ?',
                whereArgs: [shopId, oldId],
              );
            }
            await tx.delete('uoms', where: 'id = ?', whereArgs: [oldId]);
          }
          final remaining = await tx.query(
            'sync_queue',
            where: "shop_id = ? AND status != 'synced'",
            whereArgs: [shopId],
          );
          for (final q in remaining) {
            var payloadJson = q['payload_json'] as String;
            var changed = false;
            for (final entry in serverUomRemaps.entries) {
              if (payloadJson.contains(entry.key)) {
                payloadJson = payloadJson.replaceAll(entry.key, entry.value);
                changed = true;
              }
            }
            if (changed) {
              await tx.update(
                'sync_queue',
                {
                  'payload_json': payloadJson,
                  'status': 'pending',
                  'last_error': null,
                },
                where: 'event_id = ?',
                whereArgs: [q['event_id']],
              );
            }
          }
        });
      }
    }

    // 2. Pull latest server changes incrementally.
    final pullResp = await apiClient.pullChanges(shopId: shopId, sinceIso: sinceIso);
    final data = pullResp['data'] as Map<String, dynamic>? ?? {};
    final serverTime = pullResp['serverTime'] as String?;

    await db.transaction((tx) async {
      await _reconcileUomsFromServer(
        tx,
        shopId,
        data['uoms'] as List<dynamic>? ?? [],
      );

      final batch = tx.batch();
      void upsertRows(
        String table,
        List<dynamic> rows,
        Map<String, Object?> Function(Map<String, dynamic>) mapper,
      ) {
        for (final raw in rows) {
          batch.insert(
            table,
            mapper(raw as Map<String, dynamic>),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      upsertRows('items', data['items'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'sku_code': r['sku_code'],
            'name': r['name'],
            'description': r['description'],
            'base_uom_id': r['base_uom_id'],
            'image_path': r['image_path'],
            'latest_purchase_cost_paise': r['latest_purchase_cost_paise'],
            'latest_purchase_at': r['latest_purchase_at'],
            'is_active': (r['is_active'] as bool? ?? true) ? 1 : 0,
            'updated_at': r['updated_at'],
          });
      upsertRows(
        'item_uom_conversions',
        data['item_uom_conversions'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'item_id': r['item_id'],
          'uom_id': r['uom_id'],
          'factor_to_base': r['factor_to_base'],
          'is_active': (r['is_active'] as bool? ?? true) ? 1 : 0,
          'updated_at': r['updated_at'],
        },
      );
      upsertRows(
        'item_price_packs',
        data['item_price_packs'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'item_id': r['item_id'],
          'uom_id': r['uom_id'],
          'pack_qty': r['pack_qty'],
          'base_qty': r['base_qty'],
          'price_paise': r['price_paise'],
          'status': r['status'],
          'updated_at': r['updated_at'],
        },
      );
      upsertRows('customers', data['customers'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'name': r['name'],
            'phone': r['phone'],
            'address': r['address'],
            'notes': r['notes'],
            'is_active': (r['is_active'] as bool? ?? true) ? 1 : 0,
            'updated_at': r['updated_at'],
          });
      upsertRows(
        'stock_movements',
        data['stock_movements'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'item_id': r['item_id'],
          'qty_delta_base': r['qty_delta_base'],
          'movement_type': r['movement_type'],
          'ref_type': r['ref_type'],
          'ref_id': r['ref_id'],
          'note': r['note'],
          'device_id': r['device_id'],
          'event_time': r['event_time'],
        },
      );
      upsertRows('purchases', data['purchases'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'purchase_no': r['purchase_no'],
            'supplier_name': r['supplier_name'],
            'supplier_ref': r['supplier_ref'],
            'notes': r['notes'],
            'total_cost_paise': r['total_cost_paise'],
            'status': r['status'],
            'device_id': r['device_id'],
            'purchase_time': r['purchase_time'],
          });
      upsertRows(
        'purchase_lines',
        data['purchase_lines'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'purchase_id': r['purchase_id'],
          'item_id': r['item_id'],
          'item_name_snapshot': r['item_name_snapshot'],
          'uom_id': r['uom_id'],
          'uom_code_snapshot': r['uom_code_snapshot'],
          'entered_qty': r['entered_qty'],
          'conversion_factor_snapshot': r['conversion_factor_snapshot'],
          'base_qty': r['base_qty'],
          'unit_cost_paise': r['unit_cost_paise'],
          'line_cost_paise': r['line_cost_paise'],
        },
      );
      upsertRows('sales', data['sales'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'order_no': r['order_no'],
            'customer_id': r['customer_id'],
            'customer_name_snapshot': r['customer_name_snapshot'],
            'subtotal_paise': r['subtotal_paise'],
            'discount_paise': r['discount_paise'],
            'final_total_paise': r['final_total_paise'],
            'collected_paise': r['collected_paise'],
            'notes': r['notes'],
            'status': r['status'],
            'device_id': r['device_id'],
            'sale_time': r['sale_time'],
          });
      upsertRows('sale_lines', data['sale_lines'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'sale_id': r['sale_id'],
            'item_id': r['item_id'],
            'item_name_snapshot': r['item_name_snapshot'],
            'sku_code_snapshot': r['sku_code_snapshot'],
            'uom_id': r['uom_id'],
            'uom_code_snapshot': r['uom_code_snapshot'],
            'entered_qty': r['entered_qty'],
            'conversion_factor_snapshot': r['conversion_factor_snapshot'],
            'base_qty': r['base_qty'],
            'calculated_paise': r['calculated_paise'],
            'line_discount_paise': r['line_discount_paise'],
            'final_line_paise': r['final_line_paise'],
            'is_manual_price': (r['is_manual_price'] as bool? ?? false) ? 1 : 0,
            'pricing_breakdown_json': jsonEncode(r['pricing_breakdown_json'] ?? []),
          });
      upsertRows('payments', data['payments'] as List<dynamic>? ?? [], (r) => {
            'id': r['id'],
            'shop_id': r['shop_id'],
            'customer_id': r['customer_id'],
            'amount_paise': r['amount_paise'],
            'method': r['method'],
            'notes': r['notes'],
            'status': r['status'],
            'device_id': r['device_id'],
            'payment_time': r['payment_time'],
          });
      upsertRows(
        'customer_ledger',
        data['customer_ledger'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'customer_id': r['customer_id'],
          'entry_type': r['entry_type'],
          'amount_paise': r['amount_paise'],
          'ref_type': r['ref_type'],
          'ref_id': r['ref_id'],
          'notes': r['notes'],
          'device_id': r['device_id'],
          'event_time': r['event_time'],
        },
      );
      upsertRows(
        'stock_audits',
        data['stock_audits'] as List<dynamic>? ?? [],
        (r) => {
          'id': r['id'],
          'shop_id': r['shop_id'],
          'item_id': r['item_id'],
          'system_qty_base': r['system_qty_base'],
          'counted_qty_base': r['counted_qty_base'],
          'diff_qty_base': r['diff_qty_base'],
          'reason': r['reason'],
          'device_id': r['device_id'],
          'audit_time': r['audit_time'],
        },
      );
      upsertRows('sku_stock', data['sku_stock'] as List<dynamic>? ?? [], (r) => {
            'shop_id': r['shop_id'],
            'item_id': r['item_id'],
            'qty_base': r['qty_base'],
            'version': r['version'],
            'updated_at': r['updated_at'],
          });
      await batch.commit(noResult: true);
    });

    if (serverTime != null) {
      await prefs.setString(lastKey, serverTime);
    }

    return errorCount > 0
        ? 'Synced $appliedCount, $errorCount failed${firstError != null ? ': $firstError' : '.'}'
        : 'Synced $appliedCount event(s).';
  }

  // ---------------------------------------------------------------------------
  // Offline Demo Seed (two independent shops for instant testing on phone!)
  // ---------------------------------------------------------------------------
  Future<List<Shop>> seedOfflineDemoShops() async {
    const shopA = Shop(
      id: demoShopAId,
      name: 'Main Shop (Demo)',
      code: 'MAIN',
      role: 'owner',
      phone: '9876543210',
      address: 'Market Road',
    );
    const shopB = Shop(
      id: demoShopBId,
      name: 'Branch 2 (Demo)',
      code: 'BR2',
      role: 'worker',
      address: 'Station Road',
    );

    final existing = await getShops(includeDemo: true);
    if (existing.any((s) => s.id == shopA.id)) {
      return existing.where((s) => demoShopIds.contains(s.id)).toList();
    }

    await saveShops([shopA, shopB]);
    await seedDefaultUomsIfEmpty(shopA.id, queue: false);
    await seedDefaultUomsIfEmpty(shopB.id, queue: false);

    final uomsA = await getUoms(shopA.id);
    final pcsA = uomsA.firstWhere((u) => u.code == 'PCS');
    final dozA = uomsA.firstWhere((u) => u.code == 'DOZ');

    final penId = '22222222-2222-4222-8222-222222222201';
    await saveItemWithConfig(
      item: Item(
        id: penId,
        shopId: shopA.id,
        skuCode: 'SKU-0001',
        name: 'Blue Ball Pen',
        description: 'Everyday counter pen',
        baseUomId: pcsA.id,
        latestPurchaseCostPaise: 1200,
      ),
      conversions: [
        ItemUomConversion(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: penId,
          uomId: dozA.id,
          factorToBase: 12,
        ),
      ],
      pricePacks: [
        PricePack(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: penId,
          uomId: pcsA.id,
          packQty: 1,
          baseQty: 1,
          pricePaise: 1700,
        ),
        PricePack(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: penId,
          uomId: pcsA.id,
          packQty: 3,
          baseQty: 3,
          pricePaise: 5000,
        ),
        PricePack(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: penId,
          uomId: pcsA.id,
          packQty: 5,
          baseQty: 5,
          pricePaise: 8000,
        ),
      ],
      initialStockOverride: 48,
      queue: false,
    );

    final bookId = '22222222-2222-4222-8222-222222222202';
    await saveItemWithConfig(
      item: Item(
        id: bookId,
        shopId: shopA.id,
        skuCode: 'SKU-0002',
        name: 'Ruled Notebook 100p',
        baseUomId: pcsA.id,
        latestPurchaseCostPaise: 2500,
      ),
      conversions: const [],
      pricePacks: [
        PricePack(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: bookId,
          uomId: pcsA.id,
          packQty: 1,
          baseQty: 1,
          pricePaise: 3500,
        ),
        PricePack(
          id: _uuid.v4(),
          shopId: shopA.id,
          itemId: bookId,
          uomId: pcsA.id,
          packQty: 4,
          baseQty: 4,
          pricePaise: 13000,
        ),
      ],
      initialStockOverride: 3,
      queue: false,
    );

    await upsertCustomer(
      Customer(
        id: '33333333-3333-4333-8333-333333333301',
        shopId: shopA.id,
        name: 'Ramesh Traders',
        phone: '9876500001',
      ),
      queue: false,
    );

    // Independent item in Branch 2 so switching shops visibly proves zero leakage!
    final uomsB = await getUoms(shopB.id);
    final pcsB = uomsB.firstWhere((u) => u.code == 'PCS');
    final soapId = '22222222-2222-4222-8222-222222222203';
    await saveItemWithConfig(
      item: Item(
        id: soapId,
        shopId: shopB.id,
        skuCode: 'SKU-0001',
        name: 'Bath Soap Bar',
        baseUomId: pcsB.id,
        latestPurchaseCostPaise: 1800,
      ),
      conversions: const [],
      pricePacks: [
        PricePack(
          id: _uuid.v4(),
          shopId: shopB.id,
          itemId: soapId,
          uomId: pcsB.id,
          packQty: 1,
          baseQty: 1,
          pricePaise: 2500,
        ),
        PricePack(
          id: _uuid.v4(),
          shopId: shopB.id,
          itemId: soapId,
          uomId: pcsB.id,
          packQty: 4,
          baseQty: 4,
          pricePaise: 9000,
        ),
      ],
      initialStockOverride: 15,
      queue: false,
    );

    return [shopA, shopB];
  }
}
