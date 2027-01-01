import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();

  Database? _db;

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'io_manager_v2.db');
    final opened = await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
    _db = opened;
    return opened;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE shops (
        id TEXT PRIMARY KEY,
        org_id TEXT,
        name TEXT NOT NULL,
        code TEXT NOT NULL,
        role TEXT NOT NULL,
        currency_code TEXT NOT NULL DEFAULT 'INR',
        phone TEXT,
        address TEXT,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE TABLE uoms (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_uoms_shop ON uoms(shop_id)');

    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        sku_code TEXT NOT NULL,
        name TEXT NOT NULL,
        description TEXT,
        base_uom_id TEXT NOT NULL,
        image_path TEXT,
        latest_purchase_cost_paise INTEGER,
        latest_purchase_at TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_items_shop ON items(shop_id)');

    await db.execute('''
      CREATE TABLE item_uom_conversions (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        uom_id TEXT NOT NULL,
        factor_to_base INTEGER NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_conv_shop_item ON item_uom_conversions(shop_id, item_id)',
    );

    await db.execute('''
      CREATE TABLE item_price_packs (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        uom_id TEXT NOT NULL,
        pack_qty INTEGER NOT NULL,
        base_qty INTEGER NOT NULL,
        price_paise INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_packs_shop_item ON item_price_packs(shop_id, item_id)',
    );

    await db.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        name TEXT NOT NULL,
        phone TEXT,
        address TEXT,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_customers_shop ON customers(shop_id)');

    await db.execute('''
      CREATE TABLE sku_stock (
        shop_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        qty_base INTEGER NOT NULL DEFAULT 0,
        version INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (shop_id, item_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE stock_movements (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        qty_delta_base INTEGER NOT NULL,
        movement_type TEXT NOT NULL,
        ref_type TEXT NOT NULL,
        ref_id TEXT NOT NULL,
        note TEXT,
        device_id TEXT,
        event_time TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_movements_shop_item ON stock_movements(shop_id, item_id)',
    );

    await db.execute('''
      CREATE TABLE purchases (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        purchase_no TEXT NOT NULL,
        supplier_name TEXT,
        supplier_ref TEXT,
        notes TEXT,
        total_cost_paise INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'posted',
        device_id TEXT,
        purchase_time TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_purchases_shop ON purchases(shop_id)');

    await db.execute('''
      CREATE TABLE purchase_lines (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        purchase_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        item_name_snapshot TEXT NOT NULL,
        uom_id TEXT NOT NULL,
        uom_code_snapshot TEXT NOT NULL,
        entered_qty INTEGER NOT NULL,
        conversion_factor_snapshot INTEGER NOT NULL,
        base_qty INTEGER NOT NULL,
        unit_cost_paise INTEGER NOT NULL,
        line_cost_paise INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_purchase_lines_p ON purchase_lines(purchase_id)',
    );

    await db.execute('''
      CREATE TABLE sales (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        order_no TEXT NOT NULL,
        customer_id TEXT,
        customer_name_snapshot TEXT,
        subtotal_paise INTEGER NOT NULL,
        discount_paise INTEGER NOT NULL DEFAULT 0,
        final_total_paise INTEGER NOT NULL,
        collected_paise INTEGER NOT NULL DEFAULT 0,
        notes TEXT,
        status TEXT NOT NULL DEFAULT 'completed',
        device_id TEXT,
        sale_time TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_sales_shop ON sales(shop_id)');

    await db.execute('''
      CREATE TABLE sale_lines (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        sale_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        item_name_snapshot TEXT NOT NULL,
        sku_code_snapshot TEXT NOT NULL,
        uom_id TEXT NOT NULL,
        uom_code_snapshot TEXT NOT NULL,
        entered_qty INTEGER NOT NULL,
        conversion_factor_snapshot INTEGER NOT NULL,
        base_qty INTEGER NOT NULL,
        calculated_paise INTEGER NOT NULL,
        line_discount_paise INTEGER NOT NULL DEFAULT 0,
        final_line_paise INTEGER NOT NULL,
        is_manual_price INTEGER NOT NULL DEFAULT 0,
        pricing_breakdown_json TEXT NOT NULL DEFAULT '[]'
      )
    ''');
    await db.execute('CREATE INDEX idx_sale_lines_sale ON sale_lines(sale_id)');

    await db.execute('''
      CREATE TABLE payments (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        amount_paise INTEGER NOT NULL,
        method TEXT,
        notes TEXT,
        status TEXT NOT NULL DEFAULT 'posted',
        device_id TEXT,
        payment_time TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_payments_shop ON payments(shop_id)');

    await db.execute('''
      CREATE TABLE customer_ledger (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        entry_type TEXT NOT NULL,
        amount_paise INTEGER NOT NULL,
        ref_type TEXT NOT NULL,
        ref_id TEXT NOT NULL,
        notes TEXT,
        device_id TEXT,
        event_time TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_ledger_shop_cust ON customer_ledger(shop_id, customer_id)',
    );

    await db.execute('''
      CREATE TABLE stock_audits (
        id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        system_qty_base INTEGER NOT NULL,
        counted_qty_base INTEGER NOT NULL,
        diff_qty_base INTEGER NOT NULL,
        reason TEXT,
        device_id TEXT,
        audit_time TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_audits_shop ON stock_audits(shop_id)');

    await db.execute('''
      CREATE TABLE sync_queue (
        event_id TEXT PRIMARY KEY,
        shop_id TEXT NOT NULL,
        event_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_sync_queue_shop_status ON sync_queue(shop_id, status)',
    );
  }
}
