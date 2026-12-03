import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;
import '../database/db_helper.dart';
import '../models/medicine_model.dart';
import '../services/barcode_service.dart';
import 'inventory_screen.dart';

class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key});

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  List<Map<String, dynamic>> _suppliers = [];
  int? _selectedSupplierId;
  final List<Map<String, dynamic>> _cartItems = [];

  final TextEditingController _paidCtrl = TextEditingController(text: '0');
  final TextEditingController _notesCtrl = TextEditingController();
  bool _isSaving = false;

  double get _totalInvoice => _cartItems.fold(
        0.0,
        (sum, item) =>
            sum + ((item['boxes_qty'] as int) * (item['unit_cost_box'] as double)),
      );

  @override
  void initState() {
    super.initState();
    _loadSuppliers();
  }

  @override
  void dispose() {
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSuppliers() async {
    final list = await DatabaseHelper.instance.getSuppliers();
    if (mounted) setState(() => _suppliers = list);
  }

  Future<void> _addNewSupplierDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();

    final createdId = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة مورد جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'اسم المورد / الشركة *'),
            ),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'رقم الهاتف'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final id = await DatabaseHelper.instance
                  .addSupplier(nameCtrl.text, phoneCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx, id);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );

    if (createdId != null) {
      await _loadSuppliers();
      setState(() => _selectedSupplierId = createdId);
    }
  }

  /// مسح باركود الصنف: إن كان جديداً يُفتح نموذج تسجيله مباشرة
  Future<void> _scanAndAddItem() async {
    final code = await BarcodeService.scan(context);
    if (code == null || code.isEmpty || !mounted) return;

    Medicine? med = await DatabaseHelper.instance.getMedicineByBarcode(code);
    if (med == null && mounted) {
      med = await showMedicineFormDialog(context, initialBarcode: code);
    }

    if (med != null && mounted) {
      await _openAddBatchLineSheet(med);
    }
  }

  /// البحث اليدوي عن صنف مسجل مسبقاً وإضافته لفاتورة الشراء
  Future<void> _pickMedicineManually() async {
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
                    m.barcode.contains(filter))
                .toList();
            return AlertDialog(
              title: const Text('اختر صنفاً للشراء'),
              content: SizedBox(
                width: double.maxFinite,
                height: 340,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'ابحث بالاسم أو الباركود...',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => setDlgState(() => filter = v),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final m = filtered[i];
                          return ListTile(
                            title: Text(m.tradeName),
                            subtitle: Text('الرصيد الحالي: ${m.formattedStock}'),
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

    if (selected != null && mounted) {
      await _openAddBatchLineSheet(selected);
    }
  }

  /// إدخال تفاصيل الدفعة المشتراة (الكمية، البونص، التكلفة، تاريخ الصلاحية)
  Future<void> _openAddBatchLineSheet(Medicine med) async {
    final qtyCtrl = TextEditingController(text: '1');
    final bonusCtrl = TextEditingController(text: '0');
    final costCtrl = TextEditingController();
    final batchNoCtrl = TextEditingController();
    DateTime expiryDate = DateTime.now().add(const Duration(days: 365));

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'توريد: ${med.tradeName}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                Text('عدد الأشرطة في العلبة: ${med.stripsPerBox}',
                    style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'عدد العلب المشتراة *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: bonusCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'بونص (علب مجانية)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'سعر شراء العلبة *',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: batchNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'رقم التشغيلة (اختياري)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: Colors.grey),
                  ),
                  leading: const Icon(Icons.event, color: Colors.teal),
                  title: const Text('تاريخ انتهاء الصلاحية'),
                  subtitle: Text(intl.DateFormat('yyyy-MM-dd').format(expiryDate)),
                  trailing: const Text('تغيير', style: TextStyle(color: Colors.teal)),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: expiryDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 3650)),
                    );
                    if (picked != null) {
                      setSheetState(() => expiryDate = picked);
                    }
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('إضافة إلى الفاتورة'),
                    onPressed: () {
                      final boxes = int.tryParse(qtyCtrl.text) ?? 0;
                      final bonus = int.tryParse(bonusCtrl.text) ?? 0;
                      final cost = double.tryParse(costCtrl.text) ?? -1;

                      if (boxes <= 0 || cost < 0) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('أدخل كمية وسعر شراء صحيحين'),
                          ),
                        );
                        return;
                      }

                      setState(() {
                        _cartItems.add({
                          'medicine_id': med.id!,
                          'trade_name': med.tradeName,
                          'strips_per_box': med.stripsPerBox,
                          'boxes_qty': boxes,
                          'bonus_boxes': bonus,
                          'unit_cost_box': cost,
                          'expiry_date':
                              intl.DateFormat('yyyy-MM-dd').format(expiryDate),
                          'batch_number': batchNoCtrl.text.trim(),
                        });
                        _paidCtrl.text = _totalInvoice.toStringAsFixed(2);
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _saveInvoice() async {
    if (_cartItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف صنفاً واحداً على الأقل قبل الحفظ')),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final paid = double.tryParse(_paidCtrl.text) ?? 0.0;
      await DatabaseHelper.instance.savePurchaseInvoice(
        supplierId: _selectedSupplierId,
        totalAmount: _totalInvoice,
        paidAmount: paid,
        notes: _notesCtrl.text,
        items: _cartItems,
      );

      if (!mounted) return;
      setState(() {
        _cartItems.clear();
        _paidCtrl.text = '0';
        _notesCtrl.clear();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ فاتورة الشراء وتوريد الدفعات للمخزن بنجاح'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('حدث خطأ أثناء الحفظ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paid = double.tryParse(_paidCtrl.text) ?? 0.0;
    final remaining = _totalInvoice - paid;

    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة مشتريات وتوريد')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    value: _selectedSupplierId,
                    decoration: const InputDecoration(
                      labelText: 'المورد / الشركة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('مورد نقدي عام'),
                      ),
                      ..._suppliers.map((s) => DropdownMenuItem<int?>(
                            value: s['id'] as int,
                            child: Text(s['name'] as String),
                          )),
                    ],
                    onChanged: (v) => setState(() => _selectedSupplierId = v),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'إضافة مورد جديد',
                  icon: const Icon(Icons.person_add),
                  onPressed: _addNewSupplierDialog,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('مسح باركود الصنف'),
                    onPressed: _scanAndAddItem,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.search),
                    label: const Text('اختيار من القائمة'),
                    onPressed: _pickMedicineManually,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 20),
          Expanded(
            child: _cartItems.isEmpty
                ? const Center(
                    child: Text('امسح باركود الأدوية المشتراة لإضافتها هنا'),
                  )
                : ListView.builder(
                    itemCount: _cartItems.length,
                    itemBuilder: (_, i) {
                      final item = _cartItems[i];
                      final lineTotal = (item['boxes_qty'] as int) *
                          (item['unit_cost_box'] as double);
                      return Card(
                        margin: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 4),
                        child: ListTile(
                          title: Text(item['trade_name'] as String,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            'الكمية: ${item['boxes_qty']} علبة'
                            '${(item['bonus_boxes'] as int) > 0 ? ' + ${item['bonus_boxes']} بونص' : ''}'
                            ' | الصلاحية: ${item['expiry_date']}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(lineTotal.toStringAsFixed(1),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.teal)),
                              IconButton(
                                icon:
                                    const Icon(Icons.delete, color: Colors.red),
                                onPressed: () {
                                  setState(() {
                                    _cartItems.removeAt(i);
                                    _paidCtrl.text =
                                        _totalInvoice.toStringAsFixed(2);
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              border: const Border(top: BorderSide(color: Colors.black12)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الإجمالي: ${_totalInvoice.toStringAsFixed(2)}',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _paidCtrl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'المدفوع للمورد',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (remaining > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'المتبقي آجل للمورد: ${remaining.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save),
                    label: const Text('حفظ الفاتورة وتوريد للمخزن'),
                    onPressed: _isSaving ? null : _saveInvoice,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
