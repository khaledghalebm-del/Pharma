import 'package:flutter/material.dart';
import '../database/db_helper.dart';
import '../models/medicine_model.dart';
import '../services/barcode_service.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();

  List<Medicine> _medicines = [];
  List<Map<String, dynamic>> _expiringBatches = [];
  bool _onlyLowStock = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final meds = await DatabaseHelper.instance
        .getAllMedicines(searchQuery: _searchCtrl.text);
    final expiring =
        await DatabaseHelper.instance.getExpiringBatches(daysThreshold: 90);

    if (!mounted) return;
    setState(() {
      _medicines = _onlyLowStock
          ? meds.where((m) => m.totalStrips <= m.minStockStrips).toList()
          : meds;
      _expiringBatches = expiring;
      _isLoading = false;
    });
  }

  Future<void> _scanToSearch() async {
    final code = await BarcodeService.scan(context);
    if (code != null && code.isNotEmpty) {
      _searchCtrl.text = code;
      _loadData();
    }
  }

  Future<void> _openMedicineDetails(Medicine med) async {
    final batches = await DatabaseHelper.instance.getActiveBatches(med.id!);
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    med.tradeName,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.edit),
                  label: const Text('تعديل الصنف'),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final saved = await showMedicineFormDialog(context, existing: med);
                    if (saved != null) _loadData();
                  },
                ),
              ],
            ),
            Text('الباركود: ${med.barcode} | الأشرطة بالعلبة: ${med.stripsPerBox}'),
            Text(
              'بيع العلبة: ${med.boxSellPrice} | بيع الشريط: ${med.stripSellPrice}',
              style: const TextStyle(color: Colors.teal),
            ),
            const Divider(height: 24),
            const Text('الدفعات المتاحة (مرتبة حسب أقرب صلاحية):',
                style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (batches.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('لا يوجد رصيد متاح حالياً في المخزن.'),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: batches.length,
                  itemBuilder: (_, i) {
                    final b = batches[i];
                    final boxes = b.quantityStrips ~/ med.stripsPerBox;
                    final strips = b.quantityStrips % med.stripsPerBox;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.inventory_2_outlined, color: Colors.teal),
                      title: Text('الصلاحية: ${b.expiryDate}'),
                      subtitle: Text(
                        'التشغيلة: ${b.batchNumber.isEmpty ? '-' : b.batchNumber} | تكلفة العلبة: ${b.purchasePriceBox.toStringAsFixed(1)}',
                      ),
                      trailing: Text(
                        '$boxes علبة و $strips شريط',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _formatRemainingStrips(int totalStrips, int stripsPerBox) {
    if (stripsPerBox <= 1) return '$totalStrips علبة';
    final boxes = totalStrips ~/ stripsPerBox;
    final rem = totalStrips % stripsPerBox;
    if (boxes > 0 && rem > 0) return '$boxes علبة و $rem شريط';
    if (boxes > 0) return '$boxes علبة';
    return '$rem شريط';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة المخزن والصلاحية'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            const Tab(icon: Icon(Icons.medication), text: 'الأصناف والمخزون'),
            Tab(
              icon: Badge(
                isLabelVisible: _expiringBatches.isNotEmpty,
                label: Text('${_expiringBatches.length}'),
                child: const Icon(Icons.warning_amber_rounded),
              ),
              text: 'تنبيهات الصلاحية',
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('صنف جديد'),
        onPressed: () async {
          final saved = await showMedicineFormDialog(context);
          if (saved != null) _loadData();
        },
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildInventoryTab(),
          _buildExpiryAlertsTab(),
        ],
      ),
    );
  }

  Widget _buildInventoryTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _loadData(),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم التجاري أو العلمي أو الباركود...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              _loadData();
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'بحث بالباركود',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: _scanToSearch,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              FilterChip(
                label: const Text('عرض النواقص فقط'),
                selected: _onlyLowStock,
                onSelected: (val) {
                  setState(() => _onlyLowStock = val);
                  _loadData();
                },
              ),
              const Spacer(),
              Text('عدد الأصناف: ${_medicines.length}',
                  style: const TextStyle(color: Colors.grey)),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _medicines.isEmpty
                  ? const Center(child: Text('لا توجد أصناف مطابقة'))
                  : ListView.separated(
                      itemCount: _medicines.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final med = _medicines[i];
                        final isLow = med.totalStrips <= med.minStockStrips;
                        return ListTile(
                          onTap: () => _openMedicineDetails(med),
                          leading: CircleAvatar(
                            backgroundColor:
                                isLow ? Colors.red.shade100 : Colors.teal.shade100,
                            child: Icon(
                              Icons.medication_outlined,
                              color: isLow ? Colors.red : Colors.teal,
                            ),
                          ),
                          title: Text(med.tradeName,
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            '${med.scientificName.isNotEmpty ? '${med.scientificName} • ' : ''}علبة: ${med.boxSellPrice} | شريط: ${med.stripSellPrice}',
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                med.formattedStock,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: isLow ? Colors.red : Colors.teal.shade800,
                                ),
                              ),
                              if (isLow)
                                const Text('نقص مخزون',
                                    style: TextStyle(fontSize: 11, color: Colors.red)),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildExpiryAlertsTab() {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_expiringBatches.isEmpty) {
      return const Center(
        child: Text('ممتاز! لا توجد أدوية منتهية أو قريبة الانتهاء خلال 90 يوماً.'),
      );
    }

    final today = DateTime.now();
    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: _expiringBatches.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final item = _expiringBatches[i];
        final expiry = DateTime.tryParse(item['expiry_date'] as String) ?? today;
        final daysLeft = expiry.difference(today).inDays;
        final isExpired = daysLeft < 0;

        return Card(
          color: isExpired ? Colors.red.shade50 : Colors.orange.shade50,
          child: ListTile(
            leading: Icon(
              isExpired ? Icons.dangerous : Icons.schedule,
              color: isExpired ? Colors.red : Colors.orange.shade800,
            ),
            title: Text(
              item['trade_name'] as String,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'الصلاحية: ${item['expiry_date']} | الكمية: ${_formatRemainingStrips(item['quantity_strips'] as int, item['strips_per_box'] as int)}',
            ),
            trailing: Chip(
              backgroundColor: isExpired ? Colors.red : Colors.orange,
              label: Text(
                isExpired ? 'منتهي' : 'متبقي $daysLeft يوم',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// نافذة مشتركة لإضافة أو تعديل دواء (تُستخدم من شاشة المخزن وشاشة المشتريات)
Future<Medicine?> showMedicineFormDialog(
  BuildContext context, {
  Medicine? existing,
  String? initialBarcode,
}) async {
  final formKey = GlobalKey<FormState>();
  final barcodeCtrl =
      TextEditingController(text: existing?.barcode ?? initialBarcode ?? '');
  final tradeCtrl = TextEditingController(text: existing?.tradeName ?? '');
  final sciCtrl = TextEditingController(text: existing?.scientificName ?? '');
  final stripsCtrl =
      TextEditingController(text: (existing?.stripsPerBox ?? 1).toString());
  final boxPriceCtrl = TextEditingController(
      text: existing != null ? existing.boxSellPrice.toString() : '');
  final stripPriceCtrl = TextEditingController(
      text: existing != null ? existing.stripSellPrice.toString() : '');
  final minStockCtrl =
      TextEditingController(text: (existing?.minStockStrips ?? 5).toString());

  void autoCalcStripPrice() {
    final boxPrice = double.tryParse(boxPriceCtrl.text);
    final strips = int.tryParse(stripsCtrl.text);
    if (boxPrice != null && strips != null && strips > 0) {
      stripPriceCtrl.text = (boxPrice / strips).toStringAsFixed(2);
    }
  }

  return await showDialog<Medicine>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(existing == null ? 'تسجيل دواء جديد' : 'تعديل بيانات الدواء'),
      content: SingleChildScrollView(
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: barcodeCtrl,
                      decoration: const InputDecoration(labelText: 'الباركود *'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.qr_code_scanner, color: Colors.teal),
                    onPressed: () async {
                      final code = await BarcodeService.scan(ctx);
                      if (code != null) barcodeCtrl.text = code;
                    },
                  ),
                ],
              ),
              TextFormField(
                controller: tradeCtrl,
                decoration: const InputDecoration(labelText: 'الاسم التجاري *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
              ),
              TextFormField(
                controller: sciCtrl,
                decoration:
                    const InputDecoration(labelText: 'الاسم العلمي (اختياري)'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: stripsCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => autoCalcStripPrice(),
                      decoration:
                          const InputDecoration(labelText: 'أشرطة بالعلبة *'),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        return (n == null || n < 1) ? 'رقم صحيح' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: minStockCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'حد التنبيه (شريط)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: boxPriceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => autoCalcStripPrice(),
                      decoration: const InputDecoration(labelText: 'بيع العلبة *'),
                      validator: (v) =>
                          double.tryParse(v ?? '') == null ? 'مطلوب' : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: stripPriceCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'بيع الشريط *'),
                      validator: (v) =>
                          double.tryParse(v ?? '') == null ? 'مطلوب' : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: () async {
            if (!formKey.currentState!.validate()) return;
            final med = Medicine(
              id: existing?.id,
              barcode: barcodeCtrl.text.trim(),
              tradeName: tradeCtrl.text.trim(),
              scientificName: sciCtrl.text.trim(),
              stripsPerBox: int.parse(stripsCtrl.text),
              boxSellPrice: double.parse(boxPriceCtrl.text),
              stripSellPrice: double.parse(stripPriceCtrl.text),
              minStockStrips: int.tryParse(minStockCtrl.text) ?? 5,
            );
            try {
              final id = await DatabaseHelper.instance.saveMedicine(med);
              final savedMed = Medicine(
                id: existing?.id ?? id,
                barcode: med.barcode,
                tradeName: med.tradeName,
                scientificName: med.scientificName,
                stripsPerBox: med.stripsPerBox,
                boxSellPrice: med.boxSellPrice,
                stripSellPrice: med.stripSellPrice,
                minStockStrips: med.minStockStrips,
              );
              if (ctx.mounted) Navigator.pop(ctx, savedMed);
            } catch (e) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('تعذر الحفظ: تأكد من عدم تكرار الباركود'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          },
          child: const Text('حفظ الصنف'),
        ),
      ],
    ),
  );
}
