import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

class PrinterService {
  PrinterService._();
  static final PrinterService instance = PrinterService._();

  // إعدادات ترويسة الفاتورة وحجم الورق (قابلة للتعديل من شاشة التقارير)
  String pharmacyName = 'صيدلية الشفاء';
  String pharmacyPhone = '770000000';
  String currencyLabel = 'ريال';
  bool is80mm = false; // false = 58mm (384px) | true = 80mm (576px)
  String? connectedMac;
  String? connectedName;

  /// طلب أذونات البلوتوث المطلوبة على أندرويد 12 فأحدث
  Future<bool> requestPermissions() async {
    final statuses = await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();
    return statuses.values.every((s) => s.isGranted || s.isLimited);
  }

  /// جلب الطابعات المقترنة مسبقاً في إعدادات بلوتوث الهاتف
  Future<List<BluetoothInfo>> getPairedPrinters() async {
    await requestPermissions();
    return await PrintBluetoothThermal.pairedBluetooths;
  }

  /// الاتصال بطابعة محددة عبر عنوان MAC
  Future<bool> connect(BluetoothInfo device) async {
    await requestPermissions();
    final connected = await PrintBluetoothThermal.connect(
      macPrinterAddress: device.macAdress,
    );
    if (connected) {
      connectedMac = device.macAdress;
      connectedName = device.name;
    }
    return connected;
  }

  Future<bool> isConnected() async {
    return await PrintBluetoothThermal.connectionStatus;
  }

  /// طباعة فاتورة بيع مع فتح نافذة اختيار الطابعة تلقائياً إذا لم تكن متصلة
  Future<void> printWithAutoConnect(
    BuildContext context, {
    required Map<String, dynamic> invoice,
    required List<Map<String, dynamic>> items,
  }) async {
    bool connected = await isConnected();
    if (!connected && context.mounted) {
      connected = await showPrinterSelectorDialog(context);
    }
    if (!connected) return;

    try {
      await printSaleInvoice(invoice: invoice, items: items);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم إرسال الفاتورة إلى الطابعة الحرارية'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('فشلت الطباعة: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// نافذة لاختيار طابعة بلوتوث مقترنة والاتصال بها
  Future<bool> showPrinterSelectorDialog(BuildContext context) async {
    final printers = await getPairedPrinters();
    if (!context.mounted) return false;

    if (printers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'لا توجد طابعات مقترنة. قم بإقران الطابعة من إعدادات البلوتوث أولاً.'),
        ),
      );
      return false;
    }

    final selected = await showDialog<BluetoothInfo>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اختر الطابعة الحرارية'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: printers.length,
            itemBuilder: (_, i) {
              final p = printers[i];
              return ListTile(
                leading: const Icon(Icons.print, color: Colors.teal),
                title: Text(p.name),
                subtitle: Text(p.macAdress),
                onTap: () => Navigator.pop(ctx, p),
              );
            },
          ),
        ),
      ),
    );

    if (selected == null) return false;
    final ok = await connect(selected);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذر الاتصال بالطابعة، تأكد من تشغيلها وقربها'),
          backgroundColor: Colors.red,
        ),
      );
    }
    return ok;
  }

  /// تحويل الفاتورة العربية إلى صورة نقطية وإرسالها للطابعة
  Future<void> printSaleInvoice({
    required Map<String, dynamic> invoice,
    required List<Map<String, dynamic>> items,
  }) async {
    final double total = (invoice['total_amount'] as num).toDouble();
    final double paid = (invoice['paid_amount'] as num).toDouble();
    final double discount = (invoice['discount'] as num).toDouble();
    final double remaining = total - paid;
    final String dateStr =
        (invoice['invoice_date'] as String).substring(0, 16).replaceAll('T', ' ');

    final List<_ReceiptLine> lines = [
      _ReceiptLine(pharmacyName, fontSize: 28, bold: true, align: TextAlign.center),
      if (pharmacyPhone.trim().isNotEmpty)
        _ReceiptLine('هاتف: $pharmacyPhone', fontSize: 20, align: TextAlign.center),
      _ReceiptLine('--------------------------------', fontSize: 18, align: TextAlign.center),
      _ReceiptLine('رقم الفاتورة: ${invoice['invoice_number']}', fontSize: 20, bold: true),
      _ReceiptLine('التاريخ: $dateStr', fontSize: 19),
      _ReceiptLine('العميل: ${invoice['customer_name']}', fontSize: 20),
      _ReceiptLine('--------------------------------', fontSize: 18, align: TextAlign.center),
    ];

    for (final it in items) {
      final String name = it['trade_name'] as String;
      final String unit = it['unit_type'] == 'box' ? 'علبة' : 'شريط';
      final int qty = it['qty_sold'] as int;
      final double unitPrice = (it['unit_price'] as num).toDouble();
      final double lineTotal = qty * unitPrice;

      lines.add(_ReceiptLine(name, fontSize: 21, bold: true));
      lines.add(
        _ReceiptLine(
          '$qty $unit × ${unitPrice.toStringAsFixed(1)} = ${lineTotal.toStringAsFixed(1)} $currencyLabel',
          fontSize: 19,
        ),
      );
    }

    lines.add(_ReceiptLine('--------------------------------', fontSize: 18, align: TextAlign.center));
    if (discount > 0.01) {
      lines.add(_ReceiptLine('الخصم: ${discount.toStringAsFixed(2)} $currencyLabel', fontSize: 20));
    }
    lines.add(_ReceiptLine(
      'الإجمالي الصافي: ${total.toStringAsFixed(2)} $currencyLabel',
      fontSize: 24,
      bold: true,
    ));
    lines.add(_ReceiptLine('المدفوع: ${paid.toStringAsFixed(2)} $currencyLabel', fontSize: 20));
    if (remaining > 0.01) {
      lines.add(_ReceiptLine(
        'المتبقي آجل: ${remaining.toStringAsFixed(2)} $currencyLabel',
        fontSize: 21,
        bold: true,
      ));
    }
    lines.add(_ReceiptLine('--------------------------------', fontSize: 18, align: TextAlign.center));
    lines.add(_ReceiptLine('نتمنى لكم دوام الصحة والعافية', fontSize: 20, align: TextAlign.center));

    final Uint8List pngBytes = await _renderArabicReceiptToPng(
      lines: lines,
      widthPx: is80mm ? 576 : 384,
    );

    final img.Image? decoded = img.decodePng(pngBytes);
    if (decoded == null) {
      throw Exception('تعذر تجهيز صورة الفاتورة للطباعة');
    }

    final profile = await CapabilityProfile.load();
    final generator =
        Generator(is80mm ? PaperSize.mm80 : PaperSize.mm58, profile);

    final List<int> bytes = [];
    bytes.addAll(generator.reset());
    bytes.addAll(generator.imageRaster(decoded));
    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut());

    final bool sent = await PrintBluetoothThermal.writeBytes(bytes);
    if (!sent) {
      throw Exception('لم تستجب الطابعة لأمر الطباعة');
    }
  }

  /// رسم الأسطر العربية باتجاه RTL على Canvas وإخراجها كصورة PNG
  Future<Uint8List> _renderArabicReceiptToPng({
    required List<_ReceiptLine> lines,
    required int widthPx,
  }) async {
    const double padding = 12.0;
    final double contentWidth = widthPx - (padding * 2);
    final List<TextPainter> painters = [];

    double totalHeight = padding;
    for (final line in lines) {
      final tp = TextPainter(
        text: TextSpan(
          text: line.text,
          style: TextStyle(
            color: Colors.black,
            fontSize: line.fontSize,
            fontWeight: line.bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: line.align,
      )..layout(minWidth: contentWidth, maxWidth: contentWidth);

      painters.add(tp);
      totalHeight += tp.height + 6;
    }
    totalHeight += padding;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // خلفية بيضاء صلبة ضرورية حتى لا تطبع الطابعة الحرارية مساحة سوداء
    canvas.drawRect(
      Rect.fromLTWH(0, 0, widthPx.toDouble(), totalHeight),
      Paint()..color = Colors.white,
    );

    double currentY = padding;
    for (final tp in painters) {
      tp.paint(canvas, Offset(padding, currentY));
      currentY += tp.height + 6;
    }

    final picture = recorder.endRecording();
    final ui.Image uiImage =
        await picture.toImage(widthPx, totalHeight.ceil());
    final byteData =
        await uiImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}

class _ReceiptLine {
  final String text;
  final double fontSize;
  final bool bold;
  final TextAlign align;

  _ReceiptLine(
    this.text, {
    this.fontSize = 20,
    this.bold = false,
    this.align = TextAlign.right,
  });
}
