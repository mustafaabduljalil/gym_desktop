import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/shared/widgets/pagination_bar.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Full Staff & System Activity Audit Log Screen (matching /dashboard/activity-logs)
class ActivityLogsScreen extends ConsumerStatefulWidget {
  const ActivityLogsScreen({super.key});

  @override
  ConsumerState<ActivityLogsScreen> createState() => _ActivityLogsScreenState();
}

class _ActivityLogsScreenState extends ConsumerState<ActivityLogsScreen> {
  final _searchCtrl = TextEditingController();
  String _action = 'all';
  int _page = 1;
  int _pageSize = 10;
  List<Map<String, Object?>> _logs = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('activity_logs')) _load();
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
    final rows = await ref.read(gymRepositoryProvider).listActivityLogs(
          query: _searchCtrl.text,
          action: _action,
          limit: _pageSize,
          offset: (_page - 1) * _pageSize,
        );
    if (mounted) setState(() => _logs = rows);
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
                  decoration: const InputDecoration(
                    hintText: 'بحث باسم الموظف أو تفاصيل العملية...',
                    prefixIcon: Icon(LucideIcons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: _action,
                  decoration: const InputDecoration(labelText: 'نوع الحدث'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('الكل')),
                    DropdownMenuItem(value: 'login', child: Text('تسجيل دخول')),
                    DropdownMenuItem(value: 'logout', child: Text('تسجيل خروج')),
                    DropdownMenuItem(value: 'login_failed', child: Text('دخول فاشل')),
                    DropdownMenuItem(value: 'create_member', child: Text('تسجيل عضو')),
                    DropdownMenuItem(value: 'create_membership', child: Text('تفعيل اشتراك')),
                    DropdownMenuItem(value: 'collect_balance', child: Text('تحصيل متبقي')),
                    DropdownMenuItem(value: 'record_expense', child: Text('تسجيل مصروف')),
                  ],
                  onChanged: (v) {
                    setState(() => _action = v ?? 'all');
                    _load(resetPage: true);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: t.sheet,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: t.rule),
              ),
              child: _logs.isEmpty
                  ? Center(child: Text('لا توجد سجلات نشاط بعد.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الوقت')),
                          DataColumn(label: Text('الموظف')),
                          DataColumn(label: Text('الحدث')),
                          DataColumn(label: Text('التفاصيل')),
                        ],
                        rows: _logs.map((r) {
                          final act = (r['action'] ?? '').toString();
                          final color = act == 'login_failed'
                              ? t.danger
                              : (act == 'login' ? t.success : t.ink2);
                          return DataRow(cells: [
                            DataCell(Text(fmtShortDateTime(r['created_at']))),
                            DataCell(Text((r['user_name'] ?? 'النظام').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text(act, style: TextStyle(color: color, fontWeight: FontWeight.w700))),
                            DataCell(Text((r['description'] ?? '').toString())),
                          ]);
                        }).toList(),
                      ),
                    ),
            ),
          ),
          PaginationBar(
            page: _page,
            pageSize: _pageSize,
            itemCount: _logs.length,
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
