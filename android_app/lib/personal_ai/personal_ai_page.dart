import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// First isolated screen for the Personal AI module.
/// This screen stores user-entered bill details locally. It does not claim
/// to read GPay, Gmail, SMS, or other apps automatically.
class PersonalAiPage extends StatefulWidget {
  const PersonalAiPage({super.key});

  @override
  State<PersonalAiPage> createState() => _PersonalAiPageState();
}

class _PersonalAiPageState extends State<PersonalAiPage> {
  static const _storageKey = 'balu_personal_ai_bills_v1';
  final List<Map<String, dynamic>> _bills = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadBills();
  }

  Future<void> _loadBills() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw) as List;
        _bills
          ..clear()
          ..addAll(decoded.map((item) => Map<String, dynamic>.from(item as Map)));
      } catch (_) {
        // Keep the page usable if an older or damaged local value is found.
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveBills() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_bills));
    if (mounted) setState(() {});
  }

  DateTime _dateOf(Map<String, dynamic> bill) =>
      DateTime.tryParse(bill['dueDate']?.toString() ?? '') ?? DateTime(2100);

  int _daysLeft(Map<String, dynamic> bill) {
    final due = _dateOf(bill);
    final today = DateTime.now();
    return DateTime(due.year, due.month, due.day)
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
  }

  String _dateText(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _money(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '') ?? 0;
    return '₹${amount.toStringAsFixed(2)}';
  }

  Future<void> _importMessage() async {
    final message = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Paste bill reminder'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: message,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: 'Paste EB / bank / card SMS or email text here',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final raw = message.text.trim();
              if (raw.isEmpty) return;
              final amountMatch = RegExp(
                r'(?:₹|Rs\.?\s*|INR\s*)([0-9,]+(?:\.[0-9]{1,2})?)',
                caseSensitive: false,
              ).firstMatch(raw);
              final dateMatch = RegExp(
                r'\b([0-3]?\d)[/-]([01]?\d)[/-](20\d{2})\b',
              ).firstMatch(raw);
              final amount = amountMatch == null
                  ? null
                  : double.tryParse(amountMatch.group(1)!.replaceAll(',', ''));
              DateTime? dueDate;
              if (dateMatch != null) {
                dueDate = DateTime(
                  int.parse(dateMatch.group(3)!),
                  int.parse(dateMatch.group(2)!),
                  int.parse(dateMatch.group(1)!),
                );
                if (dueDate.month != int.parse(dateMatch.group(2)!) ||
                    dueDate.day != int.parse(dateMatch.group(1)!)) {
                  dueDate = null;
                }
              }
              final lower = raw.toLowerCase();
              final category = lower.contains('electricity') ||
                      lower.contains('tneb') || lower.contains('eb bill')
                  ? 'Electricity'
                  : lower.contains('credit card') || lower.contains('card payment')
                      ? 'Credit Card'
                      : lower.contains('emi') || lower.contains('loan')
                          ? 'Loan / EMI'
                          : lower.contains('recharge')
                              ? 'Mobile Recharge'
                              : lower.contains('broadband') || lower.contains('dth')
                                  ? 'Internet / DTH'
                                  : 'Other';
              final provider = raw.split(RegExp(r'[\n\r]'))
                  .map((line) => line.trim())
                  .firstWhere((line) => line.isNotEmpty, orElse: () => 'Imported bill');
              if (amount == null || dueDate == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Amount or due date not found. Please add the bill manually.'),
                  ),
                );
                return;
              }
              final confirmed = await showDialog<bool>(
                context: dialogContext,
                builder: (previewContext) => AlertDialog(
                  title: const Text('Confirm detected details'),
                  content: Text(
                    'Provider: $provider\\nCategory: $category\\nAmount: ₹${amount.toStringAsFixed(2)}\nDue date: ${_dateText(dueDate!)}\n\nPlease verify before saving.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(previewContext, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(previewContext, true),
                      child: const Text('Save bill'),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                _bills.add({
                  'id': DateTime.now().microsecondsSinceEpoch.toString(),
                  'category': category,
                  'name': provider.length > 60 ? provider.substring(0, 60) : provider,
                  'amount': amount,
                  'frequency': 'One time',
                  'source': 'User-shared message',
                  'dueDate': dueDate!.toIso8601String(),
                  'note': 'Imported from pasted text. Please verify details.',
                  'paid': false,
                  'lastUpdated': DateTime.now().toIso8601String(),
                });
                await _saveBills();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              }
            },
            child: const Text('Detect details'),
          ),
        ],
      ),
    );
    message.dispose();
  }

  Future<void> _addBill() async {
    final name = TextEditingController();
    final amount = TextEditingController();
    final note = TextEditingController();
    String category = 'Electricity';
    String source = 'Manual entry';
    String frequency = 'Monthly';
    DateTime dueDate = DateTime.now().add(const Duration(days: 30));

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) => AlertDialog(
          title: const Text('Add Bill / Payment'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    DropdownMenuItem(value: 'Electricity', child: Text('EB / Electricity')),
                    DropdownMenuItem(value: 'Credit Card', child: Text('Credit Card')),
                    DropdownMenuItem(value: 'Loan / EMI', child: Text('Loan / EMI')),
                    DropdownMenuItem(value: 'Mobile Recharge', child: Text('Mobile Recharge')),
                    DropdownMenuItem(value: 'Internet / DTH', child: Text('Internet / DTH')),
                    DropdownMenuItem(value: 'Other', child: Text('Other')),
                  ],
                  onChanged: (value) => refreshDialog(() => category = value ?? category),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Bill name / provider'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Expected amount ₹'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: frequency,
                  decoration: const InputDecoration(labelText: 'Repeat'),
                  items: const [
                    DropdownMenuItem(value: 'One time', child: Text('One time')),
                    DropdownMenuItem(value: 'Monthly', child: Text('Monthly')),
                    DropdownMenuItem(value: 'Quarterly', child: Text('Quarterly')),
                    DropdownMenuItem(value: 'Yearly', child: Text('Yearly')),
                  ],
                  onChanged: (value) => refreshDialog(() => frequency = value ?? frequency),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: source,
                  decoration: const InputDecoration(labelText: 'Information source'),
                  items: const [
                    DropdownMenuItem(value: 'Manual entry', child: Text('Manual entry')),
                    DropdownMenuItem(value: 'User-shared message', child: Text('User-shared message')),
                    DropdownMenuItem(value: 'Imported statement', child: Text('Imported statement')),
                  ],
                  onChanged: (value) => refreshDialog(() => source = value ?? source),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Due date: ${_dateText(dueDate)}'),
                  trailing: const Icon(Icons.calendar_month),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: dueDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) refreshDialog(() => dueDate = picked);
                  },
                ),
                TextField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final parsedAmount = double.tryParse(amount.text.trim());
                if (name.text.trim().isEmpty || parsedAmount == null || parsedAmount < 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter a bill name and valid amount.')),
                  );
                  return;
                }
                _bills.add({
                  'id': DateTime.now().microsecondsSinceEpoch.toString(),
                  'category': category,
                  'name': name.text.trim(),
                  'amount': parsedAmount,
                  'frequency': frequency,
                  'source': source,
                  'dueDate': dueDate.toIso8601String(),
                  'note': note.text.trim(),
                  'paid': false,
                  'lastUpdated': DateTime.now().toIso8601String(),
                });
                await _saveBills();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    name.dispose();
    amount.dispose();
    note.dispose();
  }

  Future<void> _deleteBill(Map<String, dynamic> bill) async {
    _bills.removeWhere((item) => item['id'] == bill['id']);
    await _saveBills();
  }

  Future<void> _togglePaid(Map<String, dynamic> bill) async {
    bill['paid'] = !(bill['paid'] == true);
    bill['lastUpdated'] = DateTime.now().toIso8601String();
    await _saveBills();
  }

  @override
  Widget build(BuildContext context) {
    final unpaid = _bills.where((bill) => bill['paid'] != true).toList()
      ..sort((a, b) => _dateOf(a).compareTo(_dateOf(b)));
    final overdue = unpaid.where((bill) => _daysLeft(bill) < 0).length;
    final dueSoon = unpaid.where((bill) => _daysLeft(bill) >= 0 && _daysLeft(bill) <= 7).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Balu Personal AI'),
        actions: [
          IconButton(
            tooltip: 'Paste reminder text',
            onPressed: _importMessage,
            icon: const Icon(Icons.document_scanner_outlined),
          ),
          IconButton(
            tooltip: 'Add bill',
            onPressed: _addBill,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addBill,
        icon: const Icon(Icons.add),
        label: const Text('Add Bill'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
              children: [
                const Text(
                  'உங்கள் bills மற்றும் due dates ஒரே இடத்தில்.',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Supported apps-ல் notification வந்தால் bill amount மற்றும் due date தானாகக் கண்டறிய முயற்சிக்கும். Notification preview-ல் தகவல் இல்லையெனில் கண்டறிய முடியாது. GPay / Gmail inbox direct access இல்லை.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _summaryCard('Pending', unpaid.length.toString(), Icons.receipt_long)),
                    const SizedBox(width: 8),
                    Expanded(child: _summaryCard('Due in 7 days', dueSoon.toString(), Icons.event_available)),
                    const SizedBox(width: 8),
                    Expanded(child: _summaryCard('Overdue', overdue.toString(), Icons.warning_amber)),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Upcoming payments', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (unpaid.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          const Icon(Icons.task_alt, size: 38, color: Color(0xFF80DEEA)),
                          const SizedBox(height: 8),
                          const Text('No bills added yet'),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _addBill,
                            icon: const Icon(Icons.add),
                            label: const Text('Add your first bill'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ...unpaid.map((bill) {
                  final days = _daysLeft(bill);
                  final status = days < 0
                      ? 'Overdue by ${days.abs()} day(s)'
                      : days == 0
                          ? 'Due today'
                          : 'Due in $days day(s)';
                  return Card(
                    child: ListTile(
                      isThreeLine: true,
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFF54206F),
                        child: Icon(_categoryIcon(bill['category']?.toString() ?? 'Other')),
                      ),
                      title: Text(bill['name']?.toString() ?? 'Bill'),
                      subtitle: Text(
                        '${bill['category']} • ${_dateText(_dateOf(bill))}\n'
                        '$status • ${bill['source']}',
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'paid') await _togglePaid(bill);
                          if (value == 'delete') await _deleteBill(bill);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'paid', child: Text('Mark as paid')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                const Text(
                  'Data safety: details are stored locally on this device. No payment is made automatically.',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
    );
  }

  Widget _summaryCard(String label, String value, IconData icon) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 7),
          child: Column(
            children: [
              Icon(icon, color: const Color(0xFF80DEEA), size: 21),
              const SizedBox(height: 5),
              Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ],
          ),
        ),
      );

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'Electricity':
        return Icons.bolt;
      case 'Credit Card':
        return Icons.credit_card;
      case 'Loan / EMI':
        return Icons.account_balance;
      case 'Mobile Recharge':
        return Icons.phone_android;
      case 'Internet / DTH':
        return Icons.wifi;
      default:
        return Icons.receipt_long;
    }
  }
}
