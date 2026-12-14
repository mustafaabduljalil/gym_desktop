import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Team & Staff Management Screen (matching /dashboard/users)
class TeamScreen extends ConsumerStatefulWidget {
  const TeamScreen({super.key});

  @override
  ConsumerState<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends ConsumerState<TeamScreen> {
  final _searchCtrl = TextEditingController();
  String _roleGroup = 'all';
  List<Map<String, Object?>> _users = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('users')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listTeamUsers(
          roleGroup: _roleGroup,
          query: _searchCtrl.text,
        );
    if (mounted) setState(() => _users = rows);
  }

  Future<void> _openDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (existing?['phone'] ?? '').toString());
    final emailCtrl = TextEditingController(text: (existing?['email'] ?? '').toString());
    final salaryCtrl = TextEditingController(text: ((existing?['salary'] as num?)?.toDouble() ?? 0).toStringAsFixed(0));
    var role = 'coach';
    final rawRoles = (existing?['role_names'] ?? '').toString().toLowerCase();
    if (rawRoles.contains('admin')) role = 'admin';
    if (rawRoles.contains('sale')) role = 'sale';
    if (rawRoles.contains('reception')) role = 'reception';
    if (rawRoles.contains('worker')) role = 'worker';
    var isActive = existing == null || (existing['is_active'] as num?)?.toInt() != 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة فرد للفريق' : 'تعديل بيانات الموظف', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'الاسم *')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'الهاتف')),
                const SizedBox(height: 10),
                TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'البريد الإلكتروني')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: role,
                        decoration: const InputDecoration(labelText: 'الدور'),
                        items: const [
                          DropdownMenuItem(value: 'coach', child: Text('مدرب (Coach)')),
                          DropdownMenuItem(value: 'sale', child: Text('مبيعات (Sale)')),
                          DropdownMenuItem(value: 'reception', child: Text('استقبال (Reception)')),
                          DropdownMenuItem(value: 'admin', child: Text('مدير (Admin)')),
                          DropdownMenuItem(value: 'worker', child: Text('عامل (Worker)')),
                        ],
                        onChanged: (v) => setLocal(() => role = v ?? 'coach'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: salaryCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الراتب الأساسي'))),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  value: isActive,
                  onChanged: (v) => setLocal(() => isActive = v),
                  title: const Text('الحساب نشط'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await ref.read(gymRepositoryProvider).saveTeamUser(
                      uuid: existing?['sync_uuid']?.toString(),
                      name: nameCtrl.text,
                      phone: phoneCtrl.text,
                      email: emailCtrl.text,
                      roleName: role,
                      salary: double.tryParse(salaryCtrl.text) ?? 0,
                      isActive: isActive,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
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
                  onChanged: (_) => _load(),
                  decoration: const InputDecoration(hintText: 'بحث باسم الموظف أو الهاتف...', prefixIcon: Icon(LucideIcons.search, size: 18)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _roleGroup,
                  decoration: const InputDecoration(labelText: 'الفئة'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('الكل')),
                    DropdownMenuItem(value: 'coaches', child: Text('المدربون')),
                    DropdownMenuItem(value: 'sales', child: Text('المبيعات')),
                    DropdownMenuItem(value: 'managers', child: Text('المديرون')),
                    DropdownMenuItem(value: 'workers', child: Text('العاملون')),
                  ],
                  onChanged: (v) {
                    setState(() => _roleGroup = v ?? 'all');
                    _load();
                  },
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(onPressed: () => _openDialog(), icon: const Icon(LucideIcons.userPlus, size: 16), label: const Text('إضافة موظف')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: DumbbellPanel(
              padding: EdgeInsets.zero,
              child: _users.isEmpty
                  ? Center(child: Text('لا يوجد موظفون.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الاسم')),
                          DataColumn(label: Text('الهاتف')),
                          DataColumn(label: Text('الأدوار')),
                          DataColumn(label: Text('الراتب')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('تعديل')),
                        ],
                        rows: _users.map((u) {
                          final active = (u['is_active'] as num?)?.toInt() != 0;
                          return DataRow(cells: [
                            DataCell(Text((u['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((u['phone'] ?? '—').toString())),
                            DataCell(Text((u['role_names'] ?? '[]').toString())),
                            DataCell(Text('${((u['salary'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} ج.م')),
                            DataCell(StatusPill(status: active ? 'active' : 'inactive')),
                            DataCell(TableActionButton(
                              label: 'تعديل',
                              icon: LucideIcons.pencil,
                              onPressed: () => _openDialog(u),
                            )),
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

/// Staff Attendance Screen (matching /dashboard/staff-attendance)
class StaffAttendanceScreen extends ConsumerStatefulWidget {
  const StaffAttendanceScreen({super.key});

  @override
  ConsumerState<StaffAttendanceScreen> createState() => _StaffAttendanceScreenState();
}

class _StaffAttendanceScreenState extends ConsumerState<StaffAttendanceScreen> {
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('attendances')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listStaffAttendances();
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openCheckInDialog() async {
    final users = await ref.read(gymRepositoryProvider).listTeamUsers();
    if (!mounted || users.isEmpty) return;
    var userUuid = users.first['sync_uuid'].toString();
    final notesCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('تسجيل حضور موظف', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: userUuid,
                  decoration: const InputDecoration(labelText: 'الموظف *'),
                  items: users.map((u) => DropdownMenuItem(value: u['sync_uuid'].toString(), child: Text((u['name'] ?? '').toString()))).toList(),
                  onChanged: (v) => setLocal(() => userUuid = v ?? userUuid),
                ),
                const SizedBox(height: 10),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                await ref.read(gymRepositoryProvider).staffCheckIn(userUuid: userUuid, notes: notesCtrl.text);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('تسجيل حضور'),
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
              const Text('حضور وانصراف الموظفين', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: _openCheckInDialog, icon: const Icon(LucideIcons.fingerprint, size: 16), label: const Text('تسجيل حضور موظف')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد سجلات حضور موظفين.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الموظف')),
                          DataColumn(label: Text('الحضور')),
                          DataColumn(label: Text('الانصراف')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('إجراء')),
                        ],
                        rows: _rows.map((r) {
                          final out = r['check_out']?.toString();
                          return DataRow(cells: [
                            DataCell(Text((r['user_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((r['check_in'] ?? '—').toString().replaceFirst('T', ' ').substring(0, 16))),
                            DataCell(Text(out != null ? out.replaceFirst('T', ' ').substring(0, 16) : '—')),
                            DataCell(Text((r['status'] ?? 'present').toString())),
                            DataCell(out == null
                                ? TableActionButton(
                                    label: 'تسجيل انصراف',
                                    icon: LucideIcons.logOut,
                                    tone: TableActionTone.caution,
                                    onPressed: () => ref.read(gymRepositoryProvider).staffCheckOut(r['sync_uuid'].toString()),
                                  )
                                : const Text('مكتمل')),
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

/// Vacations Screen (matching /dashboard/vacations)
class VacationsScreen extends ConsumerStatefulWidget {
  const VacationsScreen({super.key});

  @override
  ConsumerState<VacationsScreen> createState() => _VacationsScreenState();
}

class _VacationsScreenState extends ConsumerState<VacationsScreen> {
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('vacations')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listVacations();
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openAdd() async {
    final users = await ref.read(gymRepositoryProvider).listTeamUsers();
    if (!mounted || users.isEmpty) return;
    var userUuid = users.first['sync_uuid'].toString();
    var from = DateTime.now();
    var to = DateTime.now().add(const Duration(days: 1));
    final reasonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('طلب إجازة موظف', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: userUuid,
                  decoration: const InputDecoration(labelText: 'الموظف *'),
                  items: users.map((u) => DropdownMenuItem(value: u['sync_uuid'].toString(), child: Text((u['name'] ?? '').toString()))).toList(),
                  onChanged: (v) => setLocal(() => userUuid = v ?? userUuid),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('من'),
                  trailing: Text(from.toIso8601String().substring(0, 10)),
                  onTap: () async {
                    final p = await showDatePicker(context: ctx, initialDate: from, firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (p != null) setLocal(() => from = p);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إلى'),
                  trailing: Text(to.toIso8601String().substring(0, 10)),
                  onTap: () async {
                    final p = await showDatePicker(context: ctx, initialDate: to, firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (p != null) setLocal(() => to = p);
                  },
                ),
                TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'السبب')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                await ref.read(gymRepositoryProvider).createVacation(
                      userUuid: userUuid,
                      fromDateIso: from.toIso8601String().substring(0, 10),
                      toDateIso: to.toIso8601String().substring(0, 10),
                      reason: reasonCtrl.text,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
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
              const Text('إجازات الموظفين', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: _openAdd, icon: const Icon(LucideIcons.plus, size: 16), label: const Text('تسجيل إجازة')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد إجازات.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الموظف')),
                          DataColumn(label: Text('من')),
                          DataColumn(label: Text('إلى')),
                          DataColumn(label: Text('السبب')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('إجراء')),
                        ],
                        rows: _rows.map((r) {
                          final status = (r['status'] ?? 'pending').toString();
                          return DataRow(cells: [
                            DataCell(Text((r['user_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((r['from_date'] ?? '').toString())),
                            DataCell(Text((r['to_date'] ?? '').toString())),
                            DataCell(Text((r['reason'] ?? '—').toString())),
                            DataCell(StatusPill(status: status)),
                            DataCell(status == 'pending'
                                ? Row(mainAxisSize: MainAxisSize.min, children: [
                                    TableActionButton(
                                      label: 'موافقة',
                                      icon: LucideIcons.check,
                                      tone: TableActionTone.success,
                                      onPressed: () => ref.read(gymRepositoryProvider).updateVacationStatus(r['sync_uuid'].toString(), 'approved'),
                                    ),
                                    const SizedBox(width: 6),
                                    TableActionButton(
                                      label: 'رفض',
                                      icon: LucideIcons.x,
                                      tone: TableActionTone.danger,
                                      onPressed: () => ref.read(gymRepositoryProvider).updateVacationStatus(r['sync_uuid'].toString(), 'rejected'),
                                    ),
                                  ])
                                : const Text('—')),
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

/// Cash Advances & Penalties Screen (matching /dashboard/cash-advances & /dashboard/penalties)
class CashAdvancesAndPenaltiesScreen extends ConsumerStatefulWidget {
  const CashAdvancesAndPenaltiesScreen({super.key});

  @override
  ConsumerState<CashAdvancesAndPenaltiesScreen> createState() => _CashAdvancesAndPenaltiesScreenState();
}

class _CashAdvancesAndPenaltiesScreenState extends ConsumerState<CashAdvancesAndPenaltiesScreen> {
  List<Map<String, Object?>> _advances = [];
  List<Map<String, Object?>> _penalties = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('cash_advances') || t.contains('penalties')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(gymRepositoryProvider);
    final adv = await repo.listCashAdvances();
    final pen = await repo.listPenalties();
    if (mounted) setState(() { _advances = adv; _penalties = pen; });
  }

  Future<void> _addItem({required bool isPenalty}) async {
    final users = await ref.read(gymRepositoryProvider).listTeamUsers();
    if (!mounted || users.isEmpty) return;
    var userUuid = users.first['sync_uuid'].toString();
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(isPenalty ? 'تسجيل جزاء / خصم' : 'صرف سلفة نقدية', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: userUuid,
                  decoration: const InputDecoration(labelText: 'الموظف *'),
                  items: users.map((u) => DropdownMenuItem(value: u['sync_uuid'].toString(), child: Text((u['name'] ?? '').toString()))).toList(),
                  onChanged: (v) => setLocal(() => userUuid = v ?? userUuid),
                ),
                const SizedBox(height: 10),
                TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المبلغ (ج.م) *')),
                const SizedBox(height: 10),
                TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'السبب')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text) ?? 0;
                if (amt <= 0) return;
                if (isPenalty) {
                  await ref.read(gymRepositoryProvider).createPenalty(
                        userUuid: userUuid,
                        amount: amt,
                        dateIso: DateTime.now().toIso8601String().substring(0, 10),
                        reason: reasonCtrl.text,
                      );
                } else {
                  await ref.read(gymRepositoryProvider).createCashAdvance(
                        userUuid: userUuid,
                        amount: amt,
                        reason: reasonCtrl.text,
                      );
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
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
      child: DefaultTabController(
        length: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: TabBar(
                    tabs: [Tab(text: 'السلف النقدية'), Tab(text: 'الجزاءات والخصومات')],
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(onPressed: () => _addItem(isPenalty: false), icon: const Icon(LucideIcons.banknote, size: 16), label: const Text('سلفة جديدة')),
                const SizedBox(width: 8),
                FilledButton.icon(onPressed: () => _addItem(isPenalty: true), icon: const Icon(LucideIcons.triangleAlert, size: 16), label: const Text('جزاء جديد')),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TabBarView(
                children: [
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _advances.isEmpty
                        ? Center(child: Text('لا توجد سلف.', style: TextStyle(color: t.ink3)))
                        : SingleChildScrollView(
                            child: DataTable(
                              columns: const [DataColumn(label: Text('الموظف')), DataColumn(label: Text('المبلغ')), DataColumn(label: Text('السبب')), DataColumn(label: Text('الحالة'))],
                              rows: _advances.map((a) => DataRow(cells: [
                                DataCell(Text((a['user_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Text('${((a['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} ج.م')),
                                DataCell(Text((a['reason'] ?? '—').toString())),
                                DataCell(Text((a['status'] ?? 'approved').toString())),
                              ])).toList(),
                            ),
                          ),
                  ),
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _penalties.isEmpty
                        ? Center(child: Text('لا توجد جزاءات.', style: TextStyle(color: t.ink3)))
                        : SingleChildScrollView(
                            child: DataTable(
                              columns: const [DataColumn(label: Text('الموظف')), DataColumn(label: Text('المبلغ')), DataColumn(label: Text('التاريخ')), DataColumn(label: Text('السبب'))],
                              rows: _penalties.map((p) => DataRow(cells: [
                                DataCell(Text((p['user_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                                DataCell(Text('${((p['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} ج.م', style: TextStyle(color: t.danger, fontWeight: FontWeight.w700))),
                                DataCell(Text((p['date'] ?? '').toString())),
                                DataCell(Text((p['reason'] ?? '—').toString())),
                              ])).toList(),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
