import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Double-Entry Cashbox Ledger & Offline Expense Recording.
class FinanceScreen extends ConsumerStatefulWidget {
  const FinanceScreen({super.key});

  @override
  ConsumerState<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends ConsumerState<FinanceScreen> {
  List<Map<String, Object?>> _transactions = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.contains('transactions') || tables.contains('expenses')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listTransactions();
    if (mounted) setState(() => _transactions = rows);
  }

  Future<void> _addExpenseDialog() async {
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل مصروف جديد', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المبلغ (ج.م)')),
              const SizedBox(height: 10),
              TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'البيان / الملاحظات')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final amt = double.tryParse(amountCtrl.text) ?? 0;
              if (amt <= 0) return;
              await ref.read(gymRepositoryProvider).recordExpense(amount: amt, notes: notesCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ المصروف'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('دفتر الخزنة (Append-Only Double-Entry Ledger)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(
                onPressed: _addExpenseDialog,
                icon: const Icon(LucideIcons.circleMinus, size: 16),
                label: const Text('تسجيل مصروف'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: t.sheet,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.rule),
              ),
              child: _transactions.isEmpty
                  ? Center(child: Text('لا توجد حركات مالية بعد.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('التاريخ')),
                          DataColumn(label: Text('النوع')),
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('المبلغ')),
                          DataColumn(label: Text('الملاحظات')),
                        ],
                        rows: _transactions.map((tx) {
                          final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                          return DataRow(cells: [
                            DataCell(Text((tx['transaction_date'] ?? '').toString().replaceFirst('T', ' ').substring(0, 16))),
                            DataCell(Text((tx['type'] ?? '').toString())),
                            DataCell(Text((tx['client_name'] ?? '—').toString())),
                            DataCell(Text(
                              '${amt >= 0 ? '+' : ''}${amt.toStringAsFixed(2)} ج.م',
                              style: TextStyle(color: amt >= 0 ? t.success : t.danger, fontWeight: FontWeight.w800),
                            )),
                            DataCell(Text((tx['notes'] ?? '—').toString())),
                          ]);
                        }).toList(),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
