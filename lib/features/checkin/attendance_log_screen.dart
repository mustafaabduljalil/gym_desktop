import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/shared/widgets/pagination_bar.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Attendance & Gate Log Screen (matching /dashboard/check-ins)
class AttendanceLogScreen extends ConsumerStatefulWidget {
  const AttendanceLogScreen({super.key});

  @override
  ConsumerState<AttendanceLogScreen> createState() => _AttendanceLogScreenState();
}

class _AttendanceLogScreenState extends ConsumerState<AttendanceLogScreen> {
  final _searchCtrl = TextEditingController();
  String? _dateIso;
  int _page = 1;
  int _pageSize = 10;
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('check_ins')) _load();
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
    final rows = await ref.read(gymRepositoryProvider).listCheckIns(
          query: _searchCtrl.text,
          dateIso: _dateIso,
          limit: _pageSize,
          offset: (_page - 1) * _pageSize,
        );
    if (mounted) setState(() => _rows = rows);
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
                    hintText: 'بحث باسم العضو أو الكود أو الهاتف...',
                    prefixIcon: Icon(LucideIcons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: DateTime.now(),
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                  );
                  if (picked != null) {
                    setState(() => _dateIso = picked.toIso8601String().substring(0, 10));
                    _load();
                  }
                },
                icon: const Icon(LucideIcons.calendar, size: 16),
                label: Text(_dateIso ?? 'كل التواريخ'),
              ),
              if (_dateIso != null) ...[
                const SizedBox(width: 6),
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 16),
                  onPressed: () {
                    setState(() => _dateIso = null);
                    _load();
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد سجلات حضور.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الوقت')),
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('الكود')),
                          DataColumn(label: Text('الاشتراك')),
                          DataColumn(label: Text('الطريقة')),
                        ],
                        rows: _rows.map((r) {
                          return DataRow(cells: [
                            DataCell(Text(fmtShortDateTime(r['check_in_time']))),
                            DataCell(Text((r['full_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((r['client_code'] ?? '—').toString(), style: const TextStyle(fontFamily: 'monospace'))),
                            DataCell(Text((r['membership_code'] ?? '—').toString())),
                            DataCell(Text((r['check_in_method'] ?? 'manual').toString())),
                          ]);
                        }).toList(),
                      ),
                    ),
            ),
          ),
          PaginationBar(
            page: _page,
            pageSize: _pageSize,
            itemCount: _rows.length,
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
