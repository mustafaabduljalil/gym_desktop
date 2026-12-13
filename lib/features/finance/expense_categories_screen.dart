import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Expense Categories Screen (matching /dashboard/expense-categories)
class ExpenseCategoriesScreen extends ConsumerStatefulWidget {
  const ExpenseCategoriesScreen({super.key});

  @override
  ConsumerState<ExpenseCategoriesScreen> createState() => _ExpenseCategoriesScreenState();
}

class _ExpenseCategoriesScreenState extends ConsumerState<ExpenseCategoriesScreen> {
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('expense_categories')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listExpenseCategories();
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openDialog([Map<String, Object?>? existing]) async {
    final arCtrl = TextEditingController(text: (existing?['name_ar'] ?? '').toString());
    final enCtrl = TextEditingController(text: (existing?['name_en'] ?? '').toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'إضافة فئة مصروفات' : 'تعديل فئة المصروفات', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: arCtrl, decoration: const InputDecoration(labelText: 'الاسم بالعربية *')),
              const SizedBox(height: 10),
              TextField(controller: enCtrl, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية (اختياري)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (arCtrl.text.trim().isEmpty) return;
              await ref.read(gymRepositoryProvider).saveExpenseCategory(
                    uuid: existing?['sync_uuid']?.toString(),
                    nameAr: arCtrl.text,
                    nameEn: enCtrl.text,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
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
              const Text('فئات المصروفات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: () => _openDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة فئة')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد فئات مصروفات.', style: TextStyle(color: t.ink3)))
                  : ListView.separated(
                      itemCount: _rows.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                      itemBuilder: (_, i) {
                        final r = _rows[i];
                        return ListTile(
                          title: Text((r['name_ar'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text((r['name_en'] ?? '').toString()),
                          trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openDialog(r)),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
