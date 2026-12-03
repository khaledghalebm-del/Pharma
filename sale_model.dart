import 'medicine_model.dart';

class CartItem {
  final Medicine medicine;
  bool sellByBox; // true = بيع بالعلبة، false = بيع بالشريط
  int quantity;

  CartItem({
    required this.medicine,
    required this.sellByBox,
    this.quantity = 1,
  });

  /// هل يقبل الصنف التجزئة للشريط؟
  bool get canSplitToStrip => medicine.stripsPerBox > 1;

  /// سعر الوحدة المختارة حالياً (علبة أو شريط)
  double get unitPrice =>
      sellByBox ? medicine.boxSellPrice : medicine.stripSellPrice;

  /// عدد الأشرطة التي تمثلها الوحدة الواحدة
  int get stripsPerUnit => sellByBox ? medicine.stripsPerBox : 1;

  /// إجمالي الأشرطة المطلوب خصمها من المخزن لهذا السطر
  int get requiredStrips => quantity * stripsPerUnit;

  /// إجمالي السعر لهذا السطر
  double get lineTotal => quantity * unitPrice;

  String get unitLabel => sellByBox ? 'علبة' : 'شريط';
}
