import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/pagination_bar.dart';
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
  final _searchCtrl = TextEditingController();
  String _typeFilter = 'all';
  int? _pmFilter;
  int _page = 1;
  int _pageSize = 10;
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
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool resetPage = false}) async {
    if (resetPage) _page = 1;
    final rows = await ref.read(gymRepositoryProvider).listTransactions(
          query: _searchCtrl.text,
          type: _typeFilter,
          paymentMethod: _pmFilter,
          limit: _pageSize,
          offset: (_page - 1) * _pageSize,
        );
    if (mounted) setState(() => _transactions = rows);
  }

  Future<void> _addExpenseDialog() async {
    final cats = await ref.read(gymRepositoryProvider).listExpenseCategories();
    if (!mounted) return;
    final amountCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String? catUuid;
    var paymentMethod = 1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('تسجيل مصروف جديد', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (cats.isNotEmpty) ...[
                  DropdownButtonFormField<String?>(
                    initialValue: catUuid,
                    decoration: const InputDecoration(labelText: 'فئة المصروف (اختياري)'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('بدون فئة')),
                      ...cats.map((c) => DropdownMenuItem<String?>(
                            value: c['sync_uuid'].toString(),
                            child: Text((c['name_ar'] ?? '').toString()),
                          )),
                    ],
                    onChanged: (v) => setLocal(() => catUuid = v),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(controller: amountCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المبلغ (ج.م)')),
                const SizedBox(height: 10),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'البيان / الملاحظات')),
                const SizedBox(height: 12),
                PaymentMethodSelector(value: paymentMethod, onChanged: (v) => setLocal(() => paymentMethod = v)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amountCtrl.text) ?? 0;
                if (amt <= 0) return;
                await ref.read(gymRepositoryProvider).recordExpense(
                      amount: amt,
                      notes: notesCtrl.text,
                      paymentMethod: paymentMethod,
                      expenseCategoryUuid: catUuid,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ المصروف'),
            ),
          ],
        ),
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
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _load(resetPage: true),
                  decoration: const InputDecoration(hintText: 'بحث باسم العضو أو البيان...', prefixIcon: Icon(LucideIcons.search, size: 18)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  initialValue: _typeFilter,
                  decoration: const InputDecoration(labelText: 'النوع'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('الكل')),
                    DropdownMenuItem(value: 'upfront', child: Text('اشتراك جديد')),
                    DropdownMenuItem(value: 'installment', child: Text('تحصيل قسط')),
                    DropdownMenuItem(value: 'expense', child: Text('مصروف')),
                  ],
                  onChanged: (v) {
                    setState(() => _typeFilter = v ?? 'all');
                    _load(resetPage: true);
                  },
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<int?>(
                  initialValue: _pmFilter,
                  decoration: const InputDecoration(labelText: 'الدفع'),
                  items: const [
                    DropdownMenuItem<int?>(value: null, child: Text('الكل')),
                    DropdownMenuItem<int?>(value: 1, child: Text('كاش')),
                    DropdownMenuItem<int?>(value: 2, child: Text('إنستاباي')),
                    DropdownMenuItem<int?>(value: 3, child: Text('محفظة')),
                    DropdownMenuItem<int?>(value: 4, child: Text('تحويل بنكي')),
                  ],
                  onChanged: (v) {
                    setState(() => _pmFilter = v);
                    _load(resetPage: true);
                  },
                ),
              ),
              const SizedBox(width: 10),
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
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: t.rule),
              ),
              child: _transactions.isEmpty
                  ? Center(child: Text('لا توجد حركات مالية بعد.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('التاريخ')),
                          DataColumn(label: Text('النوع')),
                          DataColumn(label: Text('الدفع')),
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('المبلغ')),
                          DataColumn(label: Text('الملاحظات')),
                        ],
                        rows: _transactions.map((tx) {
                          final amt = (tx['amount'] as num?)?.toDouble() ?? 0.0;
                          final pm = (tx['payment_method'] as num?)?.toInt() ?? 1;
                          return DataRow(cells: [
                            DataCell(Text(fmtShortDateTime(tx['transaction_date']))),
                            DataCell(StatusPill(status: (tx['type'] ?? '').toString())),
                            DataCell(PaymentMethodBadge(method: pm)),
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
          PaginationBar(
            page: _page,
            pageSize: _pageSize,
            itemCount: _transactions.length,
            onPageSizeChanged: (s) {
              setState(() {
                _pageSize = s;
                _page = 1;
              });
              _load();
            },
            onPageChanged: (p) {
              setState(() => _page = p);
              _load();
            },
          ),
        ],
      ),
    );
  }
}
