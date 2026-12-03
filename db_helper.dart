import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/medicine_model.dart';
import '../models/sale_model.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('pharmacy_system.db');
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, fileName);

    return await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        // تفعيل المفاتيح الأجنبية لحماية ترابط البيانات
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. جدول الأصناف (البيانات الثابتة للأدوية)
    await db.execute('''
      CREATE TABLE medicines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode TEXT UNIQUE NOT NULL,
        trade_name TEXT NOT NULL,
        scientific_name TEXT DEFAULT '',
        strips_per_box INTEGER NOT NULL DEFAULT 1,
        box_sell_price REAL NOT NULL,
        strip_sell_price REAL NOT NULL,
        min_stock_strips INTEGER NOT NULL DEFAULT 5,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

    // 2. جدول الدفعات وتواريخ الصلاحية (المخزون الفعلي)
    await db.execute('''
      CREATE TABLE batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        medicine_id INTEGER NOT NULL,
        batch_number TEXT DEFAULT '',
        expiry_date TEXT NOT NULL,
        purchase_price_box REAL NOT NULL,
        quantity_strips INTEGER NOT NULL DEFAULT 0,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (medicine_id) REFERENCES medicines (id) ON DELETE CASCADE
      )
    ''');

    // 3. جدول الموردين
    await db.execute('''
      CREATE TABLE suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT DEFAULT '',
        balance REAL NOT NULL DEFAULT 0
      )
    ''');

    // 4. فواتير المشتريات
    await db.execute('''
      CREATE TABLE purchase_invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        supplier_id INTEGER,
        invoice_date TEXT NOT NULL,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL,
        notes TEXT DEFAULT '',
        FOREIGN KEY (supplier_id) REFERENCES suppliers (id) ON DELETE SET NULL
      )
    ''');

    // 5. تفاصيل فواتير المشتريات
    await db.execute('''
      CREATE TABLE purchase_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        medicine_id INTEGER NOT NULL,
        batch_id INTEGER NOT NULL,
        boxes_qty INTEGER NOT NULL,
        bonus_boxes INTEGER NOT NULL DEFAULT 0,
        unit_cost_box REAL NOT NULL,
        FOREIGN KEY (invoice_id) REFERENCES purchase_invoices (id) ON DELETE CASCADE,
        FOREIGN KEY (medicine_id) REFERENCES medicines (id),
        FOREIGN KEY (batch_id) REFERENCES batches (id)
      )
    ''');

    // 6. فواتير المبيعات
    await db.execute('''
      CREATE TABLE sales_invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_number TEXT UNIQUE NOT NULL,
        customer_name TEXT DEFAULT 'عميل نقدي',
        payment_type TEXT NOT NULL DEFAULT 'cash',
        invoice_date TEXT NOT NULL,
        subtotal REAL NOT NULL,
        discount REAL NOT NULL DEFAULT 0,
        total_amount REAL NOT NULL,
        paid_amount REAL NOT NULL
      )
    ''');

    // 7. تفاصيل فواتير المبيعات
    await db.execute('''
      CREATE TABLE sales_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        medicine_id INTEGER NOT NULL,
        batch_id INTEGER NOT NULL,
        unit_type TEXT NOT NULL,
        qty_sold INTEGER NOT NULL,
        strips_deducted INTEGER NOT NULL,
        unit_price REAL NOT NULL,
        cost_total REAL NOT NULL,
        FOREIGN KEY (invoice_id) REFERENCES sales_invoices (id) ON DELETE CASCADE,
        FOREIGN KEY (medicine_id) REFERENCES medicines (id),
        FOREIGN KEY (batch_id) REFERENCES batches (id)
      )
    ''');

    // فهارس لتسريع البحث بالباركود وفرز الصلاحية
    await db.execute('CREATE INDEX idx_medicines_barcode ON medicines(barcode)');
    await db.execute('CREATE INDEX idx_batches_expiry ON batches(medicine_id, expiry_date)');
  }

  /// خصم الكمية تلقائياً من الدفعة الصالحة الأقرب لانتهاء الصلاحية (FEFO)
  Future<List<Map<String, dynamic>>> deductStockFEFO({
    required Transaction txn,
    required int medicineId,
    required int requiredStrips,
    required int stripsPerBox,
  }) async {
    final now = DateTime.now();
    final todayStr =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final batches = await txn.query(
      'batches',
      where: 'medicine_id = ? AND quantity_strips > 0 AND expiry_date >= ?',
      whereArgs: [medicineId, todayStr],
      orderBy: 'expiry_date ASC',
    );

    int remainingToDeduct = requiredStrips;
    final List<Map<String, dynamic>> deductions = [];

    for (final batch in batches) {
      if (remainingToDeduct <= 0) break;

      final int batchId = batch['id'] as int;
      final int available = batch['quantity_strips'] as int;
      final double boxCost = (batch['purchase_price_box'] as num).toDouble();
      final double stripCost = boxCost / (stripsPerBox < 1 ? 1 : stripsPerBox);

      final int take =
          available >= remainingToDeduct ? remainingToDeduct : available;

      await txn.update(
        'batches',
        {'quantity_strips': available - take},
        where: 'id = ?',
        whereArgs: [batchId],
      );

      deductions.add({
        'batch_id': batchId,
        'strips_deducted': take,
        'cost_total': take * stripCost,
      });

      remainingToDeduct -= take;
    }

    if (remainingToDeduct > 0) {
      throw Exception(
          'الكمية الصالحة غير كافية لهذا الصنف (تحقق من الرصيد أو الصلاحية)');
    }

    return deductions;
  }

  /// جلب مسار ملف قاعدة البيانات للنسخ الاحتياطي
  Future<String> getDatabaseFilePath() async {
    final dbPath = await getDatabasesPath();
    return join(dbPath, 'pharmacy_system.db');
  }

  // ================== دوال الأصناف والمخزون ==================

  /// جلب جميع الأصناف مع إجمالي الرصيد (بالشريط) من جدول الدفعات
  Future<List<Medicine>> getAllMedicines({String searchQuery = ''}) async {
    final db = await database;
    final String query = searchQuery.trim();

    final result = await db.rawQuery('''
      SELECT m.*,
             CAST(COALESCE(SUM(b.quantity_strips), 0) AS INTEGER) AS total_strips
      FROM medicines m
      LEFT JOIN batches b ON m.id = b.medicine_id AND b.quantity_strips > 0
      ${query.isNotEmpty ? 'WHERE m.trade_name LIKE ? OR m.scientific_name LIKE ? OR m.barcode LIKE ?' : ''}
      GROUP BY m.id
      ORDER BY m.trade_name ASC
    ''', query.isNotEmpty ? ['%$query%', '%$query%', '%$query%'] : null);

    return result.map((row) => Medicine.fromMap(row)).toList();
  }

  /// البحث الدقيق عن صنف بالباركود
  Future<Medicine?> getMedicineByBarcode(String barcode) async {
    final db = await database;
    final result = await db.rawQuery('''
      SELECT m.*,
             CAST(COALESCE(SUM(b.quantity_strips), 0) AS INTEGER) AS total_strips
      FROM medicines m
      LEFT JOIN batches b ON m.id = b.medicine_id AND b.quantity_strips > 0
      WHERE m.barcode = ?
      GROUP BY m.id
      LIMIT 1
    ''', [barcode.trim()]);

    if (result.isEmpty) return null;
    return Medicine.fromMap(result.first);
  }

  /// إضافة صنف جديد أو تعديل صنف حالي
  Future<int> saveMedicine(Medicine medicine) async {
    final db = await database;
    final map = medicine.toMap();
    if (medicine.id == null) {
      map.remove('id');
      return await db.insert('medicines', map);
    } else {
      return await db.update(
        'medicines',
        map,
        where: 'id = ?',
        whereArgs: [medicine.id],
      );
    }
  }

  /// جلب الدفعات النشطة لصنف محدد مرتبة حسب أقرب صلاحية
  Future<List<MedicineBatch>> getActiveBatches(int medicineId) async {
    final db = await database;
    final result = await db.query(
      'batches',
      where: 'medicine_id = ? AND quantity_strips > 0',
      whereArgs: [medicineId],
      orderBy: 'expiry_date ASC',
    );
    return result.map((row) => MedicineBatch.fromMap(row)).toList();
  }

  /// جلب الدفعات المنتهية أو القريبة من انتهاء الصلاحية (الافتراضي: خلال 90 يوماً)
  Future<List<Map<String, dynamic>>> getExpiringBatches({int daysThreshold = 90}) async {
    final db = await database;
    final limitDate = DateTime.now().add(Duration(days: daysThreshold));
    final limitStr =
        '${limitDate.year.toString().padLeft(4, '0')}-${limitDate.month.toString().padLeft(2, '0')}-${limitDate.day.toString().padLeft(2, '0')}';

    return await db.rawQuery('''
      SELECT b.id AS batch_id,
             b.batch_number,
             b.expiry_date,
             b.quantity_strips,
             m.trade_name,
             m.barcode,
             m.strips_per_box
      FROM batches b
      INNER JOIN medicines m ON b.medicine_id = m.id
      WHERE b.quantity_strips > 0 AND b.expiry_date <= ?
      ORDER BY b.expiry_date ASC
    ''', [limitStr]);
  }

  // ================== دوال الموردين والمشتريات ==================

  Future<List<Map<String, dynamic>>> getSuppliers() async {
    final db = await database;
    return await db.query('suppliers', orderBy: 'name ASC');
  }

  Future<int> addSupplier(String name, String phone) async {
    final db = await database;
    return await db.insert('suppliers', {
      'name': name.trim(),
      'phone': phone.trim(),
      'balance': 0.0,
    });
  }

  /// حفظ فاتورة شراء وتوريد الدفعات للمخزن وتحديث رصيد المورد في عملية واحدة (Transaction)
  Future<int> savePurchaseInvoice({
    required int? supplierId,
    required double totalAmount,
    required double paidAmount,
    required String notes,
    required List<Map<String, dynamic>> items,
  }) async {
    final db = await database;
    final nowIso = DateTime.now().toIso8601String();

    return await db.transaction((txn) async {
      final invoiceId = await txn.insert('purchase_invoices', {
        'supplier_id': supplierId,
        'invoice_date': nowIso,
        'total_amount': totalAmount,
        'paid_amount': paidAmount,
        'notes': notes.trim(),
      });

      for (final item in items) {
        final int medicineId = item['medicine_id'] as int;
        final int stripsPerBox = item['strips_per_box'] as int;
        final int boxesQty = item['boxes_qty'] as int;
        final int bonusBoxes = item['bonus_boxes'] as int;
        final double unitCostBox = item['unit_cost_box'] as double;
        final String expiryDate = item['expiry_date'] as String;
        final String batchNumber = (item['batch_number'] ?? '') as String;

        final int totalBoxes = boxesQty + bonusBoxes;
        final int totalStrips = totalBoxes * (stripsPerBox < 1 ? 1 : stripsPerBox);

        // حساب التكلفة الفعلية للعلبة بعد توزيع البونص لضمان دقة تقارير الأرباح
        final double effectiveBoxCost =
            totalBoxes > 0 ? (boxesQty * unitCostBox) / totalBoxes : unitCostBox;

        final batchId = await txn.insert('batches', {
          'medicine_id': medicineId,
          'batch_number': batchNumber.trim(),
          'expiry_date': expiryDate,
          'purchase_price_box': effectiveBoxCost,
          'quantity_strips': totalStrips,
        });

        await txn.insert('purchase_items', {
          'invoice_id': invoiceId,
          'medicine_id': medicineId,
          'batch_id': batchId,
          'boxes_qty': boxesQty,
          'bonus_boxes': bonusBoxes,
          'unit_cost_box': unitCostBox,
        });
      }

      // تحديث الرصيد الآجل للمورد إذا كان هناك مبلغ متبقٍ
      final double remaining = totalAmount - paidAmount;
      if (supplierId != null && remaining != 0) {
        await txn.rawUpdate(
          'UPDATE suppliers SET balance = balance + ? WHERE id = ?',
          [remaining, supplierId],
        );
      }

      return invoiceId;
    });
  }

  // ================== دوال المبيعات والفواتير ==================

  /// حفظ فاتورة البيع وخصم المخزون (FEFO) في عملية ذرية واحدة
  Future<Map<String, dynamic>> saveSaleInvoice({
    required List<CartItem> items,
    required String customerName,
    required String paymentType, // 'cash' أو 'credit'
    required double subtotal,
    required double discount,
    required double totalAmount,
    required double paidAmount,
  }) async {
    final db = await database;
    final now = DateTime.now();
    final invoiceNumber =
        'INV-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';

    return await db.transaction((txn) async {
      final invoiceId = await txn.insert('sales_invoices', {
        'invoice_number': invoiceNumber,
        'customer_name':
            customerName.trim().isEmpty ? 'عميل نقدي' : customerName.trim(),
        'payment_type': paymentType,
        'invoice_date': now.toIso8601String(),
        'subtotal': subtotal,
        'discount': discount,
        'total_amount': totalAmount,
        'paid_amount': paidAmount,
      });

      for (final item in items) {
        final deductions = await deductStockFEFO(
          txn: txn,
          medicineId: item.medicine.id!,
          requiredStrips: item.requiredStrips,
          stripsPerBox: item.medicine.stripsPerBox,
        );

        if (deductions.length == 1) {
          final d = deductions.first;
          await txn.insert('sales_items', {
            'invoice_id': invoiceId,
            'medicine_id': item.medicine.id!,
            'batch_id': d['batch_id'],
            'unit_type': item.sellByBox ? 'box' : 'strip',
            'qty_sold': item.quantity,
            'strips_deducted': item.requiredStrips,
            'unit_price': item.unitPrice,
            'cost_total': d['cost_total'],
          });
        } else {
          final double effectiveStripPrice =
              item.lineTotal / item.requiredStrips;
          for (final d in deductions) {
            final int strips = d['strips_deducted'] as int;
            await txn.insert('sales_items', {
              'invoice_id': invoiceId,
              'medicine_id': item.medicine.id!,
              'batch_id': d['batch_id'],
              'unit_type': 'strip',
              'qty_sold': strips,
              'strips_deducted': strips,
              'unit_price': effectiveStripPrice,
              'cost_total': d['cost_total'],
            });
          }
        }
      }

      return {
        'id': invoiceId,
        'invoice_number': invoiceNumber,
      };
    });
  }

  /// جلب فواتير المبيعات (مع خيار تصفية فواتير الآجل غير المسددة)
  Future<List<Map<String, dynamic>>> getSalesInvoices({
    bool onlyUnpaidCredit = false,
    int limit = 100,
  }) async {
    final db = await database;
    return await db.query(
      'sales_invoices',
      where: onlyUnpaidCredit ? 'total_amount > paid_amount + 0.01' : null,
      orderBy: 'id DESC',
      limit: limit,
    );
  }

  /// جلب رأس وتفاصيل فاتورة بيع محددة
  Future<Map<String, dynamic>> getSaleInvoiceDetails(int invoiceId) async {
    final db = await database;
    final headerList = await db.query(
      'sales_invoices',
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (headerList.isEmpty) {
      throw Exception('الفاتورة غير موجودة');
    }

    final items = await db.rawQuery('''
      SELECT si.*, m.trade_name, m.barcode
      FROM sales_items si
      INNER JOIN medicines m ON si.medicine_id = m.id
      WHERE si.invoice_id = ?
      ORDER BY si.id ASC
    ''', [invoiceId]);

    return {
      'invoice': headerList.first,
      'items': items,
    };
  }

  /// تسديد دفعة من فاتورة مبيعات آجلة
  Future<void> recordCreditPayment(int invoiceId, double paymentAmount) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE sales_invoices SET paid_amount = MIN(total_amount, paid_amount + ?) WHERE id = ?',
      [paymentAmount, invoiceId],
    );
  }

  // ================== دوال التقارير والأرباح والنسخ الاحتياطي ==================

  /// ملخص مالي لفترة محددة (المبيعات، التكلفة، صافي الربح، الديون، وقيمة المخزون)
  Future<Map<String, dynamic>> getFinancialSummary({
    required String startDateIso,
    required String endDateIso,
  }) async {
    final db = await database;

    final salesRes = await db.rawQuery('''
      SELECT COUNT(*) AS invoice_count,
             COALESCE(SUM(total_amount), 0) AS total_sales,
             COALESCE(SUM(paid_amount), 0) AS total_paid,
             COALESCE(SUM(discount), 0) AS total_discount
      FROM sales_invoices
      WHERE invoice_date >= ? AND invoice_date <= ?
    ''', [startDateIso, endDateIso]);

    final costRes = await db.rawQuery('''
      SELECT COALESCE(SUM(si.cost_total), 0) AS total_cost
      FROM sales_items si
      INNER JOIN sales_invoices s ON si.invoice_id = s.id
      WHERE s.invoice_date >= ? AND s.invoice_date <= ?
    ''', [startDateIso, endDateIso]);

    final customerDebtRes = await db.rawQuery('''
      SELECT COALESCE(SUM(total_amount - paid_amount), 0) AS customer_debt
      FROM sales_invoices
      WHERE total_amount > paid_amount + 0.01
    ''');

    final supplierDebtRes = await db.rawQuery('''
      SELECT COALESCE(SUM(balance), 0) AS supplier_debt
      FROM suppliers
      WHERE balance > 0.01
    ''');

    final inventoryValRes = await db.rawQuery('''
      SELECT COALESCE(
        SUM(b.quantity_strips * (b.purchase_price_box * 1.0 / m.strips_per_box)), 0
      ) AS inventory_value
      FROM batches b
      INNER JOIN medicines m ON b.medicine_id = m.id
      WHERE b.quantity_strips > 0
    ''');

    final double totalSales =
        (salesRes.first['total_sales'] as num).toDouble();
    final double totalCost = (costRes.first['total_cost'] as num).toDouble();

    return {
      'invoice_count': (salesRes.first['invoice_count'] as num).toInt(),
      'total_sales': totalSales,
      'total_paid': (salesRes.first['total_paid'] as num).toDouble(),
      'total_discount': (salesRes.first['total_discount'] as num).toDouble(),
      'total_cost': totalCost,
      'net_profit': totalSales - totalCost,
      'customer_debt':
          (customerDebtRes.first['customer_debt'] as num).toDouble(),
      'supplier_debt':
          (supplierDebtRes.first['supplier_debt'] as num).toDouble(),
      'inventory_value':
          (inventoryValRes.first['inventory_value'] as num).toDouble(),
    };
  }

  /// أكثر الأصناف مبيعاً خلال الفترة
  Future<List<Map<String, dynamic>>> getTopSellingMedicines({
    required String startDateIso,
    required String endDateIso,
    int limit = 10,
  }) async {
    final db = await database;
    return await db.rawQuery('''
      SELECT m.trade_name,
             SUM(si.strips_deducted) AS total_strips_sold,
             SUM(si.qty_sold * si.unit_price) AS revenue,
             SUM((si.qty_sold * si.unit_price) - si.cost_total) AS profit
      FROM sales_items si
      INNER JOIN sales_invoices s ON si.invoice_id = s.id
      INNER JOIN medicines m ON si.medicine_id = m.id
      WHERE s.invoice_date >= ? AND s.invoice_date <= ?
      GROUP BY m.id
      ORDER BY revenue DESC
      LIMIT ?
    ''', [startDateIso, endDateIso, limit]);
  }

  /// إغلاق قاعدة البيانات بأمان قبل استبدال الملف عند الاستعادة
  Future<void> closeDatabase() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
