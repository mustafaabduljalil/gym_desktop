import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Employee Payroll & Trainer Commissions Report (matching /dashboard/reports)
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _monthPrefix = DateTime.now().toIso8601String().substring(0, 7);
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final data = await ref.read(gymRepositoryProvider).getPayrollReport(monthPrefix: _monthPrefix);
    if (mounted) setState(() { _rows = data; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DumbbellTableShell(
              header: Row(
                children: [
                  Text('التقرير المالي للموظفين وإيراد المدربين', style: TextStyle(color: t.ink, fontWeight: FontWeight.w900, fontSize: 16)),
                  const Spacer(),
                  SizedBox(
                    width: 150,
                    child: TextFormField(
                      initialValue: _monthPrefix,
                      decoration: const InputDecoration(labelText: 'الشهر (YYYY-MM)', prefixIcon: Icon(LucideIcons.calendar, size: 16)),
                      onChanged: (v) {
                        if (RegExp(r'^\d{4}-\d{2}$').hasMatch(v.trim())) {
                          _monthPrefix = v.trim();
                          _load();
                        }
                      },
                    ),
                  ),
                ],
              ),
              isEmpty: !_loading && _rows.isEmpty,
              emptyText: 'لا توجد بيانات موظفين.',
              child: _loading
                  ? const Center(child: Padding(padding: EdgeInsets.all(48), child: CircularProgressIndicator()))
                  : DataTable(
                      columns: const [
                        DataColumn(label: Text('الموظف')),
                        DataColumn(label: Text('الراتب الأساسي')),
                        DataColumn(label: Text('السلف')),
                        DataColumn(label: Text('الجزاءات')),
                        DataColumn(label: Text('الصافي المستحق')),
                        DataColumn(label: Text('اشتراكات المدرب')),
                        DataColumn(label: Text('إيراد المدرب')),
                      ],
                      rows: _rows.map((r) {
                        return DataRow(cells: [
                          DataCell(Text((r['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text('${(r['salary'] as double).toStringAsFixed(0)} ج.م')),
                          DataCell(Text('${(r['advances'] as double).toStringAsFixed(0)} ج.م')),
                          DataCell(Text('${(r['penalties'] as double).toStringAsFixed(0)} ج.م', style: TextStyle(color: t.danger))),
                          DataCell(Text('${(r['net_salary'] as double).toStringAsFixed(0)} ج.م', style: TextStyle(color: t.success, fontWeight: FontWeight.w800))),
                          DataCell(Text('${r['trainer_memberships']}')),
                          DataCell(Text('${(r['trainer_revenue'] as double).toStringAsFixed(0)} ج.م')),
                        ]);
                      }).toList(),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
