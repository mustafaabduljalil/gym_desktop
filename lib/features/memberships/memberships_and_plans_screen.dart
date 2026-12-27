import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/pagination_bar.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// All Memberships Screen (matching /dashboard/memberships)
class MembershipsScreen extends ConsumerStatefulWidget {
  const MembershipsScreen({super.key});

  @override
  ConsumerState<MembershipsScreen> createState() => _MembershipsScreenState();
}

class _MembershipsScreenState extends ConsumerState<MembershipsScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'all';
  int _page = 1;
  int _pageSize = 10;
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.contains('memberships') || tables.contains('clients') || tables.contains('membership_freezes')) {
        _load();
      }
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
    final rows = await ref.read(gymRepositoryProvider).listMemberships(
          status: _statusFilter,
          query: _searchCtrl.text,
          limit: _pageSize,
          offset: (_page - 1) * _pageSize,
        );
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openEditDialog(Map<String, Object?> m) async {
    final repo = ref.read(gymRepositoryProvider);
    final trainers = await repo.listTrainers();
    final plans = await repo.listAllPlans();
    if (!mounted) return;

    var planUuid = m['membership_plan_uuid']?.toString();
    var trainerUuid = m['trainer_uuid']?.toString();
    var memType = (m['membership_type'] ?? 'mix').toString();
    var status = (m['status'] ?? 'active').toString();
    final startCtrl = TextEditingController(text: (m['start_date'] ?? '').toString());
    final endCtrl = TextEditingController(text: (m['adjusted_end_date'] ?? m['end_date'] ?? '').toString());
    final totalCtrl = TextEditingController(text: ((m['total_price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0));
    final paidCtrl = TextEditingController(text: ((m['price_paid'] as num?)?.toDouble() ?? 0).toStringAsFixed(0));
    final notesCtrl = TextEditingController(text: (m['notes'] ?? '').toString());

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('تعديل الاشتراك (${m['code']})', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (plans.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: planUuid,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الباقة'),
                      items: plans.map((p) => DropdownMenuItem<String?>(value: p['sync_uuid'].toString(), child: Text((p['name'] ?? '').toString()))).toList(),
                      onChanged: (v) => setLocal(() => planUuid = v),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String?>(
                          initialValue: trainerUuid,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'الكابتن'),
                          items: [
                            const DropdownMenuItem<String?>(value: null, child: Text('بدون مدرب')),
                            ...trainers.map((tr) => DropdownMenuItem<String?>(value: tr['sync_uuid'].toString(), child: Text((tr['name'] ?? '').toString()))),
                          ],
                          onChanged: (v) => setLocal(() => trainerUuid = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: memType,
                          decoration: const InputDecoration(labelText: 'النوع'),
                          items: const [
                            DropdownMenuItem(value: 'mix', child: Text('مختلط')),
                            DropdownMenuItem(value: 'female', child: Text('سيدات')),
                          ],
                          onChanged: (v) => setLocal(() => memType = v ?? 'mix'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: startCtrl, decoration: const InputDecoration(labelText: 'البداية (YYYY-MM-DD)'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: endCtrl, decoration: const InputDecoration(labelText: 'النهاية (YYYY-MM-DD)'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: totalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الإجمالي'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: paidCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدفوع'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: status,
                          decoration: const InputDecoration(labelText: 'الحالة'),
                          items: const [
                            DropdownMenuItem(value: 'active', child: Text('نشط')),
                            DropdownMenuItem(value: 'expired', child: Text('منتهي')),
                            DropdownMenuItem(value: 'cancelled', child: Text('ملغي')),
                            DropdownMenuItem(value: 'transferred', child: Text('محوّل')),
                          ],
                          onChanged: (v) => setLocal(() => status = v ?? 'active'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات')),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                await repo.updateMembershipFull(
                  membershipUuid: m['sync_uuid'].toString(),
                  planUuid: planUuid,
                  trainerUuid: trainerUuid,
                  membershipType: memType,
                  startDateIso: startCtrl.text.trim(),
                  endDateIso: endCtrl.text.trim(),
                  status: status,
                  totalPrice: double.tryParse(totalCtrl.text) ?? 0,
                  pricePaid: double.tryParse(paidCtrl.text) ?? 0,
                  notes: notesCtrl.text,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTransferDialog(Map<String, Object?> m) async {
    final searchCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    List<Map<String, Object?>> hits = [];
    Map<String, Object?>? target;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('تحويل الاشتراك (${m['code']})', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('العضو الحالي: ${m['client_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (target != null)
                  ListTile(
                    title: Text((target!['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text((target!['phone'] ?? '').toString()),
                    trailing: IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: () => setLocal(() => target = null)),
                  )
                else ...[
                  TextField(
                    controller: searchCtrl,
                    decoration: const InputDecoration(labelText: 'ابحث عن العضو المستلم للتحويل...', prefixIcon: Icon(LucideIcons.search, size: 16)),
                    onChanged: (q) async {
                      final r = await ref.read(gymRepositoryProvider).searchMembers(q, limit: 6);
                      setLocal(() => hits = r);
                    },
                  ),
                  if (hits.isNotEmpty)
                    SizedBox(
                      height: 140,
                      child: ListView.builder(
                        itemCount: hits.length,
                        itemBuilder: (_, i) => ListTile(
                          dense: true,
                          title: Text((hits[i]['full_name'] ?? '').toString()),
                          trailing: Text((hits[i]['phone'] ?? '').toString()),
                          onTap: () => setLocal(() {
                            target = hits[i];
                            hits = [];
                          }),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 10),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات التحويل')),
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
              onPressed: target == null
                  ? null
                  : () async {
                      try {
                        final newCode = await ref.read(gymRepositoryProvider).transferMembership(
                              sourceMembershipUuid: m['sync_uuid'].toString(),
                              targetClientUuid: target!['sync_uuid'].toString(),
                              notes: notesCtrl.text,
                            );
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('تم تحويل الاشتراك بنجاح (كود جديد: $newCode) ✅')),
                          );
                        }
                      } catch (e) {
                        setLocal(() => err = e.toString().replaceFirst('Exception: ', ''));
                      }
                    },
              child: const Text('تأكيد التحويل'),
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
          Expanded(
            child: DumbbellTableShell(
              header: Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('الاشتراكات', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: () => showAddMembershipModal(context, ref),
                        icon: const Icon(LucideIcons.plus, size: 15),
                        label: const Text('إضافة اشتراك'),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        height: 40,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => _load(resetPage: true),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          decoration: InputDecoration(
                            hintText: 'العضو أو الهاتف أو كود الاشتراك...',
                            hintStyle: TextStyle(fontSize: 12, color: t.ink3),
                            prefixIcon: Icon(LucideIcons.search, size: 15, color: t.ink3),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(999)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final opt in const [
                              ('all', 'الكل'),
                              ('active', 'نشط'),
                              ('expired', 'منتهي'),
                              ('cancelled', 'ملغي'),
                            ])
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  setState(() => _statusFilter = opt.$1);
                                  _load(resetPage: true);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: _statusFilter == opt.$1 ? t.accent : Colors.transparent,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: _statusFilter == opt.$1 ? FontWeight.w800 : FontWeight.w700,
                                      color: _statusFilter == opt.$1 ? t.accentInk : t.ink2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              isEmpty: _rows.isEmpty,
              emptyText: 'لا توجد اشتراكات مطابقة.',
              child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الكود')),
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('الباقة')),
                          DataColumn(label: Text('الكابتن')),
                          DataColumn(label: Text('الانتهاء')),
                          DataColumn(label: Text('المدفوع / الإجمالي')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('إجراءات')),
                        ],
                        rows: _rows.map((m) {
                          final status = (m['status'] ?? '').toString();
                          final paid = (m['price_paid'] as num?)?.toDouble() ?? 0;
                          final total = (m['total_price'] as num?)?.toDouble() ?? 0;
                          final rem = (m['remaining_amount'] as num?)?.toDouble() ?? 0;
                          return DataRow(cells: [
                            DataCell(Text((m['code'] ?? '').toString(), style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700))),
                            DataCell(Text('${m['client_name'] ?? '—'}\n${m['client_phone'] ?? ''}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                            DataCell(Text((m['plan_name'] ?? '—').toString())),
                            DataCell(Text((m['trainer_name'] ?? '—').toString())),
                            DataCell(Text((m['adjusted_end_date'] ?? m['end_date'] ?? '—').toString())),
                            DataCell(Text('${paid.toStringAsFixed(0)} / ${total.toStringAsFixed(0)} ج.م')),
                            DataCell(StatusPill(status: status)),
                            DataCell(Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (rem > 0) ...[
                                  TableActionButton(
                                    label: 'تحصيل (${rem.toStringAsFixed(0)})',
                                    icon: LucideIcons.banknote,
                                    tone: TableActionTone.primary,
                                    onPressed: () => showCollectBalanceModal(
                                      context,
                                      ref,
                                      membershipUuid: m['sync_uuid'].toString(),
                                      memberName: (m['client_name'] ?? '').toString(),
                                      memberCode: (m['client_code'] ?? '').toString(),
                                      remainingAmount: rem,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                TableActionButton(
                                  label: 'تعديل',
                                  icon: LucideIcons.pencil,
                                  tone: TableActionTone.neutral,
                                  onPressed: () => _openEditDialog(m),
                                ),
                                if (status == 'active') ...[
                                  const SizedBox(width: 6),
                                  TableActionButton(
                                    label: 'تحويل',
                                    icon: LucideIcons.arrowLeftRight,
                                    tone: TableActionTone.neutral,
                                    onPressed: () => _openTransferDialog(m),
                                  ),
                                  const SizedBox(width: 6),
                                  TableActionButton(
                                    label: 'إلغاء',
                                    icon: LucideIcons.x,
                                    tone: TableActionTone.danger,
                                    onPressed: () => ref.read(gymRepositoryProvider).updateMembershipStatus(
                                          membershipUuid: m['sync_uuid'].toString(),
                                          status: 'cancelled',
                                        ),
                                  ),
                                ],
                              ],
                            )),
                          ]);
                        }).toList(),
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

/// Membership Plans Screen (matching /dashboard/membership-plans)
class PlansScreen extends ConsumerStatefulWidget {
  const PlansScreen({super.key});

  @override
  ConsumerState<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends ConsumerState<PlansScreen> {
  List<Map<String, Object?>> _plans = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.contains('membership_plans') || tables.contains('membership_categories')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listAllPlans();
    if (mounted) setState(() => _plans = rows);
  }

  Future<void> _openPlanDialog([Map<String, Object?>? existing]) async {
    final cats = await ref.read(gymRepositoryProvider).listCategories();
    if (!mounted) return;
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final daysCtrl = TextEditingController(text: (existing?['duration_days'] ?? 30).toString());
    final priceCtrl = TextEditingController(text: (existing?['price'] ?? 0).toString());
    final freezeDaysCtrl = TextEditingController(text: (existing?['max_freeze_days'] ?? 0).toString());
    final freezeCntCtrl = TextEditingController(text: (existing?['max_freeze_count'] ?? 0).toString());
    final sessionsCtrl = TextEditingController(text: (existing?['sessions_count'] ?? 0).toString());
    final invCtrl = TextEditingController(text: (existing?['invitation_limit'] ?? 0).toString());
    var catUuid = existing?['membership_category_uuid']?.toString();
    var isActive = existing == null || (existing['is_active'] as num?)?.toInt() != 0;
    var canFreeze = existing == null || (existing['can_freeze'] as num?)?.toInt() != 0;
    var limitedSessions = (existing?['has_limited_sessions'] as num?)?.toInt() == 1;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة باقة جديدة' : 'تعديل الباقة', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم الباقة *')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: catUuid,
                    decoration: const InputDecoration(labelText: 'الفئة'),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('بدون فئة')),
                      ...cats.map((c) => DropdownMenuItem<String?>(
                            value: c['sync_uuid'].toString(),
                            child: Text((c['name'] ?? '').toString()),
                          )),
                    ],
                    onChanged: (v) => setLocal(() => catUuid = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: daysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة (يوم) *'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر (ج.م) *'))),
                      const SizedBox(width: 10),
                      Expanded(child: TextField(controller: invCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد الدعوات'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    value: canFreeze,
                    onChanged: (v) => setLocal(() => canFreeze = v),
                    title: const Text('تسمح بالتجميد'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (canFreeze)
                    Row(
                      children: [
                        Expanded(child: TextField(controller: freezeDaysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'أقصى أيام تجميد'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: freezeCntCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'أقصى مرات تجميد'))),
                      ],
                    ),
                  SwitchListTile.adaptive(
                    value: limitedSessions,
                    onChanged: (v) => setLocal(() => limitedSessions = v),
                    title: const Text('باقة بعدد حصص محدد'),
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (limitedSessions)
                    TextField(controller: sessionsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد الحصص')),
                  SwitchListTile.adaptive(
                    value: isActive,
                    onChanged: (v) => setLocal(() => isActive = v),
                    title: const Text('الباقة مفعّلة'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await ref.read(gymRepositoryProvider).savePlan(
                      uuid: existing?['sync_uuid']?.toString(),
                      name: nameCtrl.text,
                      categoryUuid: catUuid,
                      durationDays: int.tryParse(daysCtrl.text) ?? 30,
                      price: double.tryParse(priceCtrl.text) ?? 0,
                      isActive: isActive,
                      canFreeze: canFreeze,
                      maxFreezeDays: int.tryParse(freezeDaysCtrl.text) ?? 0,
                      maxFreezeCount: int.tryParse(freezeCntCtrl.text) ?? 0,
                      hasLimitedSessions: limitedSessions,
                      sessionsCount: int.tryParse(sessionsCtrl.text) ?? 0,
                      invitationLimit: int.tryParse(invCtrl.text) ?? 0,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ الباقة'),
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
          Expanded(
            child: DumbbellTableShell(
              header: Row(
                children: [
                  Text('الباقات والأسعار', style: TextStyle(color: t.ink, fontWeight: FontWeight.w900, fontSize: 16)),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () => _openPlanDialog(),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('إضافة باقة'),
                  ),
                ],
              ),
              isEmpty: _plans.isEmpty,
              emptyText: 'لا توجد باقات.',
              child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الاسم')),
                          DataColumn(label: Text('الفئة')),
                          DataColumn(label: Text('المدة')),
                          DataColumn(label: Text('السعر')),
                          DataColumn(label: Text('الدعوات')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('تعديل')),
                        ],
                        rows: _plans.map((p) {
                          final active = (p['is_active'] as num?)?.toInt() != 0;
                          return DataRow(cells: [
                            DataCell(Text((p['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((p['category_name'] ?? '—').toString())),
                            DataCell(Text('${p['duration_days']} يوم')),
                            DataCell(Text('${(p['price'] as num?)?.toStringAsFixed(0) ?? 0} ج.م', style: const TextStyle(fontWeight: FontWeight.w800))),
                            DataCell(Text('${p['invitation_limit'] ?? 0}')),
                            DataCell(StatusPill(status: active ? 'active' : 'inactive')),
                            DataCell(IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openPlanDialog(p))),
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

/// Membership Categories Screen (matching /dashboard/membership-categories)
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  List<Map<String, Object?>> _cats = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('membership_categories')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listCategories();
    if (mounted) setState(() => _cats = rows);
  }

  Future<void> _openDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final codeCtrl = TextEditingController(text: (existing?['code'] ?? '').toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'إضافة فئة جديدة' : 'تعديل الفئة', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم الفئة *')),
              const SizedBox(height: 10),
              TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'الكود (اختياري)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await ref.read(gymRepositoryProvider).saveCategory(
                    uuid: existing?['sync_uuid']?.toString(),
                    name: nameCtrl.text,
                    code: codeCtrl.text,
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
              const Text('فئات الاشتراكات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: () => _openDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة فئة')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _cats.isEmpty
                  ? Center(child: Text('لا توجد فئات.', style: TextStyle(color: t.ink3)))
                  : ListView.separated(
                      itemCount: _cats.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                      itemBuilder: (_, i) {
                        final c = _cats[i];
                        return ListTile(
                          title: Text((c['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text((c['code'] ?? '').toString()),
                          trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openDialog(c)),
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

/// Freezes Screen (matching /dashboard/membership-freezes)
class FreezesScreen extends ConsumerStatefulWidget {
  const FreezesScreen({super.key});

  @override
  ConsumerState<FreezesScreen> createState() => _FreezesScreenState();
}

class _FreezesScreenState extends ConsumerState<FreezesScreen> {
  List<Map<String, Object?>> _freezes = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('membership_freezes')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listFreezes();
    if (mounted) setState(() => _freezes = rows);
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
                  Text('طلبات وسجل التجميد', style: TextStyle(color: t.ink, fontWeight: FontWeight.w900, fontSize: 16)),
                ],
              ),
              isEmpty: _freezes.isEmpty,
              emptyText: 'لا توجد طلبات تجميد.',
              child: DataTable(
                        columns: const [
                          DataColumn(label: Text('العضو')),
                          DataColumn(label: Text('الاشتراك')),
                          DataColumn(label: Text('من')),
                          DataColumn(label: Text('إلى')),
                          DataColumn(label: Text('الأيام')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('ملاحظات')),
                          DataColumn(label: Text('إجراء')),
                        ],
                        rows: _freezes.map((f) {
                          final approved = (f['is_approved'] as num?)?.toInt() == 1;
                          return DataRow(cells: [
                            DataCell(Text((f['client_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((f['membership_code'] ?? '—').toString())),
                            DataCell(Text((f['from_date'] ?? '').toString())),
                            DataCell(Text((f['to_date'] ?? '').toString())),
                            DataCell(Text('${f['days']} يوم')),
                            DataCell(StatusPill(status: approved ? 'approved' : 'pending')),
                            DataCell(Text((f['notes'] ?? '—').toString())),
                            DataCell(approved
                                ? const Text('—')
                                : TableActionButton(
                                    label: 'اعتماد',
                                    icon: LucideIcons.check,
                                    tone: TableActionTone.success,
                                    onPressed: () => ref.read(gymRepositoryProvider).approveFreeze(f['sync_uuid'].toString()),
                                  )),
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
