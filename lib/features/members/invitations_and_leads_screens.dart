import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Invitations Screen (matching /dashboard/invitations)
class InvitationsScreen extends ConsumerStatefulWidget {
  const InvitationsScreen({super.key});

  @override
  ConsumerState<InvitationsScreen> createState() => _InvitationsScreenState();
}

class _InvitationsScreenState extends ConsumerState<InvitationsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('invitations')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listInvitations(query: _searchCtrl.text);
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openCreateDialog() async {
    final memberships = await ref.read(gymRepositoryProvider).listMemberships(status: 'active', limit: 60);
    if (!mounted) return;
    String? memUuid = memberships.isNotEmpty ? memberships.first['sync_uuid']?.toString() : null;
    final guestCtrl = TextEditingController();
    final nidCtrl = TextEditingController();
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('إصدار دعوة جديدة', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: memUuid,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'اشتراك العضو *'),
                  items: memberships
                      .map((m) => DropdownMenuItem(
                            value: m['sync_uuid'].toString(),
                            child: Text('${m['client_name']} (${m['code']})'),
                          ))
                      .toList(),
                  onChanged: (v) => setLocal(() => memUuid = v),
                ),
                const SizedBox(height: 10),
                TextField(controller: guestCtrl, decoration: const InputDecoration(labelText: 'اسم الضيف (اختياري للاستخدام الفوري)')),
                const SizedBox(height: 10),
                TextField(controller: nidCtrl, decoration: const InputDecoration(labelText: 'الرقم القومي للضيف (اختياري)')),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: TextStyle(color: ctx.tokens.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (memUuid == null) return;
                try {
                  final code = await ref.read(gymRepositoryProvider).createInvitation(
                        membershipUuid: memUuid!,
                        guestName: guestCtrl.text,
                        guestNationalId: nidCtrl.text,
                      );
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('تم إصدار الدعوة بكود $code ✅')),
                    );
                  }
                } catch (e) {
                  setLocal(() => err = e.toString().replaceFirst('Exception: ', ''));
                }
              },
              child: const Text('إصدار الدعوة'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _useInvitationDialog(Map<String, Object?> inv) async {
    final guestCtrl = TextEditingController();
    final nidCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تسجيل استخدام الدعوة (${inv['code']})', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: guestCtrl, decoration: const InputDecoration(labelText: 'اسم الضيف *')),
              const SizedBox(height: 10),
              TextField(controller: nidCtrl, decoration: const InputDecoration(labelText: 'الرقم القومي (اختياري)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (guestCtrl.text.trim().isEmpty) return;
              await ref.read(gymRepositoryProvider).markInvitationUsed(
                    invitationUuid: inv['sync_uuid'].toString(),
                    guestName: guestCtrl.text,
                    guestNationalId: nidCtrl.text,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('تأكيد الاستخدام'),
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
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _load(),
                  decoration: const InputDecoration(
                    hintText: 'بحث بكود الدعوة أو اسم العضو أو الضيف...',
                    prefixIcon: Icon(LucideIcons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(onPressed: _openCreateDialog, icon: const Icon(LucideIcons.ticket, size: 16), label: const Text('إصدار دعوة')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد دعوات.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('كود الدعوة')),
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('الاشتراك')),
                          DataColumn(label: Text('الضيف')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('إجراء')),
                        ],
                        rows: _rows.map((r) {
                          final status = (r['status'] ?? 'pending').toString();
                          return DataRow(cells: [
                            DataCell(Text((r['code'] ?? '').toString(), style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700))),
                            DataCell(Text((r['client_name'] ?? '—').toString())),
                            DataCell(Text((r['membership_code'] ?? '—').toString())),
                            DataCell(Text((r['used_by_name'] ?? '—').toString())),
                            DataCell(StatusPill(status: status == 'used' ? 'used' : 'available')),
                            DataCell(status == 'used'
                                ? const Text('—')
                                : TableActionButton(
                                    label: 'تسجيل استخدام',
                                    icon: LucideIcons.check,
                                    tone: TableActionTone.success,
                                    onPressed: () => _useInvitationDialog(r),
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

/// Leads Screen (matching /dashboard/leads)
class LeadsScreen extends ConsumerStatefulWidget {
  const LeadsScreen({super.key});

  @override
  ConsumerState<LeadsScreen> createState() => _LeadsScreenState();
}

class _LeadsScreenState extends ConsumerState<LeadsScreen> {
  final _searchCtrl = TextEditingController();
  String _status = 'all';
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('leads')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listLeads(status: _status, query: _searchCtrl.text);
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openLeadDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['full_name'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (existing?['phone'] ?? '').toString());
    final sourceCtrl = TextEditingController(text: (existing?['source'] ?? '').toString());
    final notesCtrl = TextEditingController(text: (existing?['notes'] ?? '').toString());
    var status = (existing?['status'] ?? 'new').toString();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'عميل محتمل جديد' : 'تعديل بيانات العميل المحتمل', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'الاسم *')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'رقم الهاتف *')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'الحالة'),
                  items: const [
                    DropdownMenuItem(value: 'new', child: Text('جديد')),
                    DropdownMenuItem(value: 'contacted', child: Text('تم التواصل')),
                    DropdownMenuItem(value: 'interested', child: Text('مهتم')),
                    DropdownMenuItem(value: 'converted', child: Text('تم التحويل لعضو')),
                    DropdownMenuItem(value: 'lost', child: Text('غير مهتم')),
                  ],
                  onChanged: (v) => setLocal(() => status = v ?? 'new'),
                ),
                const SizedBox(height: 10),
                TextField(controller: sourceCtrl, decoration: const InputDecoration(labelText: 'المصدر (فيسبوك، زيارة، إحالة...)')),
                const SizedBox(height: 10),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) return;
                await ref.read(gymRepositoryProvider).saveLead(
                      uuid: existing?['sync_uuid']?.toString(),
                      fullName: nameCtrl.text,
                      phone: phoneCtrl.text,
                      status: status,
                      source: sourceCtrl.text,
                      notes: notesCtrl.text,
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
                  decoration: const InputDecoration(hintText: 'بحث بالاسم أو الهاتف...', prefixIcon: Icon(LucideIcons.search, size: 18)),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: const InputDecoration(labelText: 'الحالة'),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('الكل')),
                    DropdownMenuItem(value: 'new', child: Text('جديد')),
                    DropdownMenuItem(value: 'contacted', child: Text('تم التواصل')),
                    DropdownMenuItem(value: 'interested', child: Text('مهتم')),
                    DropdownMenuItem(value: 'converted', child: Text('تم التحويل')),
                  ],
                  onChanged: (v) {
                    setState(() => _status = v ?? 'all');
                    _load();
                  },
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(onPressed: () => _openLeadDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة عميل محتمل')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا يوجد عملاء محتملون.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الاسم')),
                          DataColumn(label: Text('الهاتف')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('المصدر')),
                          DataColumn(label: Text('ملاحظات')),
                          DataColumn(label: Text('إجراءات')),
                        ],
                        rows: _rows.map((r) {
                          final status = (r['status'] ?? 'new').toString();
                          return DataRow(cells: [
                            DataCell(Text((r['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((r['phone'] ?? '').toString())),
                            DataCell(StatusPill(status: status)),
                            DataCell(Text((r['source'] ?? '—').toString())),
                            DataCell(Text((r['notes'] ?? '—').toString())),
                            DataCell(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openLeadDialog(r)),
                                if (status != 'converted') ...[
                                  const SizedBox(width: 6),
                                  TableActionButton(
                                    label: 'تحويل لعضو',
                                    icon: LucideIcons.userPlus,
                                    tone: TableActionTone.primary,
                                    onPressed: () async {
                                      final ok = await showMemberOnboardingModal(context, ref);
                                      if (ok) {
                                        await ref.read(gymRepositoryProvider).saveLead(
                                              uuid: r['sync_uuid'].toString(),
                                              fullName: (r['full_name'] ?? '').toString(),
                                              phone: (r['phone'] ?? '').toString(),
                                              status: 'converted',
                                              source: r['source']?.toString(),
                                              notes: r['notes']?.toString(),
                                            );
                                      }
                                    },
                                  ),
                                ],
                              ],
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
