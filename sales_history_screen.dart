import 'package:flutter/material.dart';
import '../database/db_helper.dart';
import '../services/printer_service.dart';

class SalesHistoryScreen extends StatefulWidget {
  final int? initialInvoiceId;
  const SalesHistoryScreen({super.key, this.initialInvoiceId});

  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  List<Map<String, dynamic>> _invoices = [];
  bool _onlyUnpaidCredit = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadInvoices().then((_) {
      if (widget.initialInvoiceId != null && mounted) {
        _openInvoiceDetails(widget.initialInvoiceId!);
      }
    });
  }

  Future<void> _loadInvoices() async {
    setState(() => _isLoading = true);
    final rows = await DatabaseHelper.instance.getSalesInvoices(
      onlyUnpaidCredit: _onlyUnpaidCredit,
    );
    if (mounted) {
      setState(() {
        _invoices = rows;
        _isLoading = false;
      });
    }
  }

  Future<void> _openInvoiceDetails(int invoiceId) async {
    final details =
        await DatabaseHelper.instance.getSaleInvoiceDetails(invoiceId);
    if (!mounted) return;

    final inv = details['invoice'] as Map<String, dynamic>;
    final items = details['items'] as List<Map<String, dynamic>>;
    final double total = (inv['total_amount'] as num).toDouble();
    final double paid = (inv['paid_amount'] as num).toDouble();
    final double remaining = total - paid;

    await showModalBottomSheet(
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
            Text(
              'فاتورة رقم: ${inv['invoice_number']}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text('العميل: ${inv['customer_name']}'),
            Text('التاريخ: ${(inv['invoice_date'] as String).substring(0, 16).replaceAll('T', ' ')}'),
            const Divider(height: 20),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final it = items[i];
                  final unit = it['unit_type'] == 'box' ? 'علبة' : 'شريط';
                  final qty = it['qty_sold'] as int;
                  final price = (it['unit_price'] as num).toDouble();
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(it['trade_name'] as String),
                    subtitle: Text('$qty $unit × ${price.toStringAsFixed(2)}'),
                    trailing: Text(
                      (qty * price).toStringAsFixed(2),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  );
                },
              ),
            ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الإجمالي: ${total.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('المدفوع: ${paid.toStringAsFixed(2)}',
                    style: const TextStyle(color: Colors.green)),
                if (remaining > 0.01)
                  Text('المتبقي: ${remaining.toStringAsFixed(2)}',
                      style: const TextStyle(
                          color: Colors.red, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (remaining > 0.01)
                  Expanded(
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.payments),
                      label: const Text('تسديد دفعة'),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _showPaymentDialog(invoiceId, remaining);
                      },
                    ),
                  ),
                if (remaining > 0.01) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.print),
                    label: const Text('طباعة حرارية'),
                    onPressed: () async {
                      await PrinterService.instance.printWithAutoConnect(
                        context,
                        invoice: inv,
                        items: items,
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPaymentDialog(int invoiceId, double maxRemaining) async {
    final amountCtrl =
        TextEditingController(text: maxRemaining.toStringAsFixed(2));
    final confirmed = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسديد دفعة من الآجل'),
        content: TextField(
          controller: amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'المبلغ المسدد (المتبقي ${maxRemaining.toStringAsFixed(2)})',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(amountCtrl.text) ?? 0;
              if (val > 0) Navigator.pop(ctx, val);
            },
            child: const Text('تأكيد السداد'),
          ),
        ],
      ),
    );

    if (confirmed != null) {
      await DatabaseHelper.instance.recordCreditPayment(invoiceId, confirmed);
      await _loadInvoices();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('سجل فواتير المبيعات والآجل')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('الآجل غير المسدد فقط'),
                  selected: _onlyUnpaidCredit,
                  onSelected: (v) {
                    setState(() => _onlyUnpaidCredit = v);
                    _loadInvoices();
                  },
                ),
                const Spacer(),
                Text('العدد: ${_invoices.length}',
                    style: const TextStyle(color: Colors.grey)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _invoices.isEmpty
                    ? const Center(child: Text('لا توجد فواتير'))
                    : ListView.separated(
                        itemCount: _invoices.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final inv = _invoices[i];
                          final total = (inv['total_amount'] as num).toDouble();
                          final paid = (inv['paid_amount'] as num).toDouble();
                          final rem = total - paid;
                          final isCredit = rem > 0.01;

                          return ListTile(
                            onTap: () => _openInvoiceDetails(inv['id'] as int),
                            leading: CircleAvatar(
                              backgroundColor: isCredit
                                  ? Colors.orange.shade100
                                  : Colors.green.shade100,
                              child: Icon(
                                isCredit ? Icons.schedule : Icons.check,
                                color: isCredit ? Colors.orange : Colors.green,
                              ),
                            ),
                            title: Text(inv['customer_name'] as String,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              '${inv['invoice_number']} • ${(inv['invoice_date'] as String).substring(0, 10)}',
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(total.toStringAsFixed(2),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                if (isCredit)
                                  Text('متبقي: ${rem.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.red)),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
