import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../database/db_helper.dart';
import '../services/printer_service.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _period = 'today'; // 'today' | 'month' | 'all'
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _topItems = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadReports();
  }

  (String, String) _getDateRange() {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day, 23, 59, 59)
        .toIso8601String();

    if (_period == 'today') {
      final start = DateTime(now.year, now.month, now.day).toIso8601String();
      return (start, end);
    } else if (_period == 'month') {
      final start = DateTime(now.year, now.month, 1).toIso8601String();
      return (start, end);
    } else {
      return ('2000-01-01T00:00:00', end);
    }
  }

  Future<void> _loadReports() async {
    setState(() => _isLoading = true);
    final (start, end) = _getDateRange();

    final summary = await DatabaseHelper.instance.getFinancialSummary(
      startDateIso: start,
      endDateIso: end,
    );
    final top = await DatabaseHelper.instance.getTopSellingMedicines(
      startDateIso: start,
      endDateIso: end,
    );

    if (mounted) {
      setState(() {
        _summary = summary;
        _topItems = top;
        _isLoading = false;
      });
    }
  }

  Future<void> _backupDatabase() async {
    try {
      final dbPath = await DatabaseHelper.instance.getDatabaseFilePath();
      final dbFile = File(dbPath);
      if (!await dbFile.exists()) {
        _showMsg('ملف قاعدة البيانات غير موجود بعد');
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final backupPath = p.join(tempDir.path, 'pharmacy_backup_$stamp.db');

      await dbFile.copy(backupPath);
      await Share.shareXFiles(
        [XFile(backupPath)],
        text: 'نسخة احتياطية لنظام إدارة الصيدلية ($stamp)',
      );
    } catch (e) {
      _showMsg('تعذر إنشاء النسخة الاحتياطية: $e');
    }
  }

  Future<void> _restoreDatabase() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد استعادة النسخة الاحتياطية'),
        content: const Text(
          'سيتم استبدال جميع البيانات الحالية بمحتوى ملف النسخة المختارة. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('استعادة', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.any);
      if (picked == null || picked.files.single.path == null) return;

      final sourceFile = File(picked.files.single.path!);
      if (!sourceFile.path.endsWith('.db')) {
        _showMsg('اختر ملف نسخة احتياطية بامتداد .db');
        return;
      }

      final dbPath = await DatabaseHelper.instance.getDatabaseFilePath();
      await DatabaseHelper.instance.closeDatabase();
      await sourceFile.copy(dbPath);

      await _loadReports();
      _showMsg('تمت استعادة البيانات بنجاح', color: Colors.green);
    } catch (e) {
      _showMsg('فشلت الاستعادة: $e');
    }
  }

  Future<void> _openPrinterSettingsDialog() async {
    final nameCtrl =
        TextEditingController(text: PrinterService.instance.pharmacyName);
    final phoneCtrl =
        TextEditingController(text: PrinterService.instance.pharmacyPhone);
    final currCtrl =
        TextEditingController(text: PrinterService.instance.currencyLabel);
    bool is80 = PrinterService.instance.is80mm;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('إعدادات الفاتورة والطابعة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الصيدلية'),
                ),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'رقم الهاتف'),
                ),
                TextField(
                  controller: currCtrl,
                  decoration: const InputDecoration(labelText: 'العملة'),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ورق عريض 80mm'),
                  subtitle: Text(is80 ? 'العرض الحالي: 80mm' : 'العرض الحالي: 58mm'),
                  value: is80,
                  onChanged: (v) => setDlgState(() => is80 = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () {
                PrinterService.instance.pharmacyName = nameCtrl.text.trim();
                PrinterService.instance.pharmacyPhone = phoneCtrl.text.trim();
                PrinterService.instance.currencyLabel = currCtrl.text.trim();
                PrinterService.instance.is80mm = is80;
                Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  void _showMsg(String msg, {Color color = Colors.red}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final curr = PrinterService.instance.currencyLabel;

    return Scaffold(
      appBar: AppBar(
        title: const Text('التقارير والأرباح والأمان'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: _loadReports,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadReports,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'today', label: Text('اليوم')),
                      ButtonSegment(value: 'month', label: Text('هذا الشهر')),
                      ButtonSegment(value: 'all', label: Text('الكل')),
                    ],
                    selected: {_period},
                    onSelectionChanged: (s) {
                      setState(() => _period = s.first);
                      _loadReports();
                    },
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.6,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    children: [
                      _statCard(
                        'إجمالي المبيعات',
                        '${(_summary['total_sales'] ?? 0).toStringAsFixed(1)} $curr',
                        'عدد الفواتير: ${_summary['invoice_count'] ?? 0}',
                        Colors.teal,
                      ),
                      _statCard(
                        'صافي الربح التقديري',
                        '${(_summary['net_profit'] ?? 0).toStringAsFixed(1)} $curr',
                        'التكلفة: ${(_summary['total_cost'] ?? 0).toStringAsFixed(1)}',
                        Colors.green.shade700,
                      ),
                      _statCard(
                        'ديون العملاء (آجل)',
                        '${(_summary['customer_debt'] ?? 0).toStringAsFixed(1)} $curr',
                        'مستحقات لك على العملاء',
                        Colors.orange.shade800,
                      ),
                      _statCard(
                        'قيمة المخزون بالتكلفة',
                        '${(_summary['inventory_value'] ?? 0).toStringAsFixed(1)} $curr',
                        'آجل الموردين: ${(_summary['supplier_debt'] ?? 0).toStringAsFixed(1)}',
                        Colors.indigo,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('أكثر الأصناف مبيعاً',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  if (_topItems.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('لا توجد مبيعات في الفترة المحددة'),
                      ),
                    )
                  else
                    Card(
                      child: Column(
                        children: _topItems.map((item) {
                          final rev = (item['revenue'] as num).toDouble();
                          final prof = (item['profit'] as num).toDouble();
                          return ListTile(
                            dense: true,
                            title: Text(item['trade_name'] as String,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                                'الكمية المباعة: ${item['total_strips_sold']} شريط'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('${rev.toStringAsFixed(1)} $curr',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                Text('ربح: ${prof.toStringAsFixed(1)}',
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.green)),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  const SizedBox(height: 18),
                  const Text('الطابعة الحرارية والنسخ الاحتياطي',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading:
                              const Icon(Icons.bluetooth, color: Colors.blue),
                          title: const Text('الاتصال بالطابعة الحرارية'),
                          subtitle: Text(
                            PrinterService.instance.connectedName ??
                                'غير متصلة حالياً (اضغط للاختيار)',
                          ),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () async {
                            await PrinterService.instance
                                .showPrinterSelectorDialog(context);
                            setState(() {});
                          },
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading:
                              const Icon(Icons.settings, color: Colors.teal),
                          title: const Text('ترويسة الفاتورة وعرض الورق'),
                          subtitle: Text(
                            '${PrinterService.instance.pharmacyName} • ${PrinterService.instance.is80mm ? "80mm" : "58mm"}',
                          ),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: _openPrinterSettingsDialog,
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading:
                              const Icon(Icons.backup, color: Colors.green),
                          title: const Text('نسخ احتياطي ومشاركة قاعدة البيانات'),
                          subtitle: const Text(
                              'احفظ نسخة يومية على جوجل درايف أو واتساب'),
                          onTap: _backupDatabase,
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading:
                              const Icon(Icons.restore, color: Colors.red),
                          title: const Text('استعادة نسخة احتياطية (.db)'),
                          subtitle: const Text(
                              'استرجاع البيانات من ملف محفوظ سابقاً'),
                          onTap: _restoreDatabase,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _statCard(String title, String value, String sub, Color color) {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(title,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold, color: color),
              ),
            ),
            const SizedBox(height: 2),
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
