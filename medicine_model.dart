class Medicine {
  final int? id;
  final String barcode;
  final String tradeName;
  final String scientificName;
  final int stripsPerBox;       // عدد الأشرطة داخل العلبة (1 إذا كانت العلبة لا تُجزأ)
  final double boxSellPrice;    // سعر بيع العلبة
  final double stripSellPrice;  // سعر بيع الشريط
  final int minStockStrips;     // حد التنبيه للنواقص (بالشريط)
  final int totalStrips;        // إجمالي الرصيد المتاح (يُحسب من الدفعات)

  Medicine({
    this.id,
    required this.barcode,
    required this.tradeName,
    this.scientificName = '',
    this.stripsPerBox = 1,
    required this.boxSellPrice,
    required this.stripSellPrice,
    this.minStockStrips = 5,
    this.totalStrips = 0,
  });

  /// عرض الرصيد بشكل مفهوم: مثال "4 علبة و 2 شريط"
  String get formattedStock {
    if (stripsPerBox <= 1) return '$totalStrips علبة';
    final int boxes = totalStrips ~/ stripsPerBox;
    final int remainingStrips = totalStrips % stripsPerBox;

    if (boxes > 0 && remainingStrips > 0) {
      return '$boxes علبة و $remainingStrips شريط';
    } else if (boxes > 0) {
      return '$boxes علبة';
    } else {
      return '$remainingStrips شريط';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'barcode': barcode.trim(),
        'trade_name': tradeName.trim(),
        'scientific_name': scientificName.trim(),
        'strips_per_box': stripsPerBox < 1 ? 1 : stripsPerBox,
        'box_sell_price': boxSellPrice,
        'strip_sell_price': stripSellPrice,
        'min_stock_strips': minStockStrips,
      };

  factory Medicine.fromMap(Map<String, dynamic> map) => Medicine(
        id: map['id'] as int?,
        barcode: map['barcode'] as String,
        tradeName: map['trade_name'] as String,
        scientificName: (map['scientific_name'] ?? '') as String,
        stripsPerBox: (map['strips_per_box'] ?? 1) as int,
        boxSellPrice: (map['box_sell_price'] as num).toDouble(),
        stripSellPrice: (map['strip_sell_price'] as num).toDouble(),
        minStockStrips: (map['min_stock_strips'] ?? 5) as int,
        totalStrips: (map['total_strips'] ?? 0) as int,
      );
}

class MedicineBatch {
  final int? id;
  final int medicineId;
  final String batchNumber;
  final String expiryDate;        // صيغة قياسية YYYY-MM-DD لسهولة الفرز
  final double purchasePriceBox;  // سعر شراء العلبة لهذه الدفعة
  final int quantityStrips;       // الكمية المتبقية في الدفعة (بالشريط)

  MedicineBatch({
    this.id,
    required this.medicineId,
    this.batchNumber = '',
    required this.expiryDate,
    required this.purchasePriceBox,
    required this.quantityStrips,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'medicine_id': medicineId,
        'batch_number': batchNumber.trim(),
        'expiry_date': expiryDate,
        'purchase_price_box': purchasePriceBox,
        'quantity_strips': quantityStrips,
      };

  factory MedicineBatch.fromMap(Map<String, dynamic> map) => MedicineBatch(
        id: map['id'] as int?,
        medicineId: map['medicine_id'] as int,
        batchNumber: (map['batch_number'] ?? '') as String,
        expiryDate: map['expiry_date'] as String,
        purchasePriceBox: (map['purchase_price_box'] as num).toDouble(),
        quantityStrips: map['quantity_strips'] as int,
      );
}
