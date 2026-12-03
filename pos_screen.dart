import 'package:flutter/material.dart';
import '../database/db_helper.dart';
import '../models/medicine_model.dart';
import '../models/sale_model.dart';
import '../services/barcode_service.dart';
import 'sales_history_screen.dart';

class PosScreen extends StatefulWidget {
  const PosScreen({super.key});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final List<CartItem> _cart = [];
  final TextEditingController _discountCtrl = TextEditingController(text: '0');
  final TextEditingController _paidCtrl = TextEditingController(text: '0');
  final TextEditingController _customerCtrl = TextEditingController();

  String _paymentType = 'cash'; // 'cash' أو 'credit'
  bool _isSaving = false;

  double get _subtotal =>
      _cart.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get _discount {
    final d = double.tryParse(_discountCtrl.text) ?? 0.0;
    if (d < 0) return 0.0;
    return d > _subtotal ? _subtotal : d;
  }

  double get _netTotal => _subtotal - _discount;

  @override
  void dispose() {
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    _customerCtrl.dispose();
    super.dispose();
  }

  int _stripsInCartFor(int medicineId, {int? excludeIndex}) {
    int total = 0;
    for (int i = 0; i < _cart.length; i++) {
      if (i == excludeIndex) continue;
      if (_cart[i].medicine.id == medicineId) {
        total += _cart[i].requiredStrips;
      }
    }
    return total;
  }

  void _syncPaidField() {
    if (_paymentType == 'cash') {
      _paidCtrl.text = _netTotal.toStringAsFixed(2);
    }
  }

  void _showMsg(String msg, {Color color = Colors.red}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  void _addMedicineToCart(Medicine med) {
    if (med.totalStrips <= 0) {
      _showMsg('نفد رصيد "${med.tradeName}" من المخزن');
      return;
    }

    final int alreadyInCart = _stripsInCartFor(med.id!);
    final int availableLeft = med.totalStrips - alreadyInCart;

    if (availableLeft <= 0) {
      _showMsg('وصلت للحد الأقصى المتاح في المخزن لصنف "${med.tradeName}"');
      return;
    }

    final existingIdx = _cart.indexWhere((c) => c.medicine.id == med.id);
    if (existingIdx != -1) {
      final item = _cart[existingIdx];
      if (availableLeft >= item.stripsPerUnit) {
        setState(() {
          item.quantity += 1;
          _syncPaidField();
        });
      } else {
        _showMsg('المتبقي في المخزن لا يكفي لإضافة ${item.unitLabel} أخرى');
      }
      return;
    }

    final bool defaultBox = availableLeft >= med.stripsPerBox;
    setState(() {
      _cart.add(CartItem(medicine: med, sellByBox: defaultBox, quantity: 1));
      _syncPaidField();
    });
  }

  Future<void> _scanBarcodeToSell() async {
    final code = await BarcodeService.scan(context);
    if (code == null || code.isEmpty || !mounted) return;

    final med = await DatabaseHelper.instance.getMedicineByBarcode(code);
    if (med == null) {
      _showMsg('لا يوجد صنف مسجل بالباركود: $code');
      return;
    }
    _addMedicineToCart(med);
  }

  Future<void> _searchAndAddMedicine() async {
    final allMeds = await DatabaseHelper.instance.getAllMedicines();
    if (!mounted) return;

    final selected = await showDialog<Medicine>(
      context: context,
      builder: (ctx) {
        String filter = '';
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final filtered = allMeds
                .where((m) =>
                    m.tradeName.toLowerCase().contains(filter.toLowerCase()) ||
                    m.scientificName
                        .toLowerCase()
                        .contains(filter.toLowerCase()) ||
                    m.barcode.contains(filter))
                .toList();

            return AlertDialog(
              title: const Text('إضافة دواء للبيع'),
              content: SizedBox(
                width: double.maxFinite,
                height: 360,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'ابحث بالاسم التجاري أو العلمي أو الباركود...',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setDlgState(() => filter = v),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(child: Text('لا توجد نتائج'))
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final m = filtered[i];
                                final outOfStock = m.totalStrips <= 0;
                                return ListTile(
                                  enabled: !outOfStock,
                                  title: Text(m.tradeName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold)),
                                  subtitle: Text(
                                    'علبة: ${m.boxSellPrice} | شريط: ${m.stripSellPrice} • الرصيد: ${m.formattedStock}',
                                  ),
                                  trailing: outOfStock
                                      ? const Text('نفد',
                                          style: TextStyle(color: Colors.red))
                                      : const Icon(Icons.add_circle,
                                          color: Colors.teal),
                                  onTap: () => Navigator.pop(ctx, m),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (selected != null) _addMedicineToCart(selected);
  }

  void _toggleUnit(int index, bool toBox) {
    final item = _cart[index];
    if (item.sellByBox == toBox) return;

    final int otherStrips =
        _stripsInCartFor(item.medicine.id!, excludeIndex: index);
    final int newRequired =
        item.quantity * (toBox ? item.medicine.stripsPerBox : 1);

    if (otherStrips + newRequired > item.medicine.totalStrips) {
      if (toBox && otherStrips + item.medicine.stripsPerBox <= item.medicine.totalStrips) {
        setState(() {
          item.sellByBox = true;
          item.quantity = 1;
          _syncPaidField();
        });
        _showMsg('تم ضبط الكمية إلى 1 علبة وفق الرصيد المتاح',
            color: Colors.orange);
      } else {
        _showMsg('الرصيد المتاح لا يكفي للبيع بالعلبة');
      }
      return;
    }

    setState(() {
      item.sellByBox = toBox;
      _syncPaidField();
    });
  }

  void _changeQty(int index, int delta) {
    final item = _cart[index];
    final newQty = item.quantity + delta;

    if (newQty <= 0) {
      setState(() {
        _cart.removeAt(index);
        _syncPaidField();
      });
      return;
    }

    final int otherStrips =
        _stripsInCartFor(item.medicine.id!, excludeIndex: index);
    final int needed = newQty * item.stripsPerUnit;

    if (otherStrips + needed > item.medicine.totalStrips) {
      _showMsg('الكمية المطلوبة تتجاوز المتاح في المخزن (${item.medicine.formattedStock})');
      return;
    }

    setState(() {
      item.quantity = newQty;
      _syncPaidField();
    });
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty) {
      _showMsg('السلة فارغة، أضف دواءً واحداً على الأقل');
      return;
    }

    if (_paymentType == 'credit' && _customerCtrl.text.trim().isEmpty) {
      _showMsg('أدخل اسم العميل لتسجيل فاتورة آجلة');
      return;
    }

    final double paid = _paymentType == 'cash'
        ? _netTotal
        : (double.tryParse(_paidCtrl.text) ?? 0.0);

    if (paid < 0 || paid > _netTotal + 0.01) {
      _showMsg('المبلغ المدفوع غير منطقي مقارنة بالإجمالي');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final result = await DatabaseHelper.instance.saveSaleInvoice(
        items: _cart,
        customerName: _customerCtrl.text,
        paymentType: _paymentType,
        subtotal: _subtotal,
        discount: _discount,
        totalAmount: _netTotal,
        paidAmount: paid,
      );

      final int savedId = result['id'] as int;
      final String invNumber = result['invoice_number'] as String;
      final double savedTotal = _netTotal;
      final double savedPaid = paid;

      if (!mounted) return;
      setState(() {
        _cart.clear();
        _discountCtrl.text = '0';
        _paidCtrl.text = '0';
        _customerCtrl.clear();
        _paymentType = 'cash';
      });

      await _showInvoiceSuccessDialog(
        invoiceId: savedId,
        invoiceNumber: invNumber,
        total: savedTotal,
        paid: savedPaid,
      );
    } catch (e) {
      _showMsg(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _showInvoiceSuccessDialog({
    required int invoiceId,
    required String invoiceNumber,
    required double total,
    required double paid,
  }) async {
    final remaining = total - paid;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 48),
        title: const Text('تم حفظ فاتورة البيع'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('رقم الفاتورة: $invoiceNumber'),
            Text('الإجمالي الصافي: ${total.toStringAsFixed(2)}'),
            Text('المدفوع: ${paid.toStringAsFixed(2)}'),
            if (remaining > 0.01)
              Text(
                'المتبقي آجل: ${remaining.toStringAsFixed(2)}',
                style: const TextStyle(
                    color: Colors.red, fontWeight: FontWeight.bold),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.print),
            label: const Text('معاينة / طباعة'),
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      SalesHistoryScreen(initialInvoiceId: invoiceId),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('نقطة البيع (POS)'),
        actions: [
          IconButton(
            tooltip: 'سجل المبيعات والآجل',
            icon: const Icon(Icons.receipt_long),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SalesHistoryScreen()),
              );
            },
          ),
          if (_cart.isNotEmpty)
            IconButton(
              tooltip: 'تفريغ السلة',
              icon: const Icon(Icons.delete_sweep),
              onPressed: () => setState(() {
                _cart.clear();
                _discountCtrl.text = '0';
                _paidCtrl.text = '0';
              }),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('مسح باركود للبيع'),
                    onPressed: _scanBarcodeToSell,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.search),
                    label: const Text('بحث'),
                    onPressed: _searchAndAddMedicine,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _cart.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.point_of_sale,
                            size: 64, color: Colors.black26),
                        SizedBox(height: 8),
                        Text('امسح باركود الدواء أو ابحث بالاسم لبدء البيع'),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: _cart.length,
                    itemBuilder: (_, i) => _buildCartItemCard(i),
                  ),
          ),
          _buildCheckoutPanel(),
        ],
      ),
    );
  }

  Widget _buildCartItemCard(int index) {
    final item = _cart[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.medicine.tradeName,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                Text(
                  item.lineTotal.toStringAsFixed(2),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.teal),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'المتاح: ${item.medicine.formattedStock} • سعر الـ${item.unitLabel}: ${item.unitPrice}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('علبة'),
                  selected: item.sellByBox,
                  onSelected: (_) => _toggleUnit(index, true),
                ),
                const SizedBox(width: 6),
                if (item.canSplitToStrip)
                  ChoiceChip(
                    label: const Text('شريط'),
                    selected: !item.sellByBox,
                    onSelected: (_) => _toggleUnit(index, false),
                  ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline,
                      color: Colors.red),
                  onPressed: () => _changeQty(index, -1),
                ),
                Text(
                  '${item.quantity}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline,
                      color: Colors.teal),
                  onPressed: () => _changeQty(index, 1),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckoutPanel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        border: const Border(top: BorderSide(color: Colors.black12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ChoiceChip(
                label: const Text('نقدي'),
                selected: _paymentType == 'cash',
                onSelected: (_) => setState(() {
                  _paymentType = 'cash';
                  _syncPaidField();
                }),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('آجل'),
                selected: _paymentType == 'credit',
                onSelected: (_) => setState(() {
                  _paymentType = 'credit';
                  _paidCtrl.text = '0';
                }),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _discountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(_syncPaidField),
                  decoration: const InputDecoration(
                    labelText: 'خصم',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          if (_paymentType == 'credit') ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _customerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم العميل (مطلوب للآجل) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _paidCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'المدفوع',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('الصافي للدفع',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                  Text(
                    _netTotal.toStringAsFixed(2),
                    style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.teal),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline),
                    label: Text(_paymentType == 'cash'
                        ? 'إتمام البيع النقدي'
                        : 'حفظ الفاتورة الآجلة'),
                    onPressed: _isSaving ? null : _completeSale,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
