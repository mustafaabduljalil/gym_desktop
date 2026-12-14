import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Future<void> showMemberProfileModal(
  BuildContext context,
  WidgetRef ref,
  String clientUuid,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _MemberProfileDialog(clientUuid: clientUuid),
  );
}

class _MemberProfileDialog extends ConsumerStatefulWidget {
  const _MemberProfileDialog({required this.clientUuid});
  final String clientUuid;

  @override
  ConsumerState<_MemberProfileDialog> createState() => _MemberProfileDialogState();
}

class _MemberProfileDialogState extends ConsumerState<_MemberProfileDialog> {
  Map<String, dynamic>? _profile;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await ref.read(gymRepositoryProvider).getClientProfile(widget.clientUuid);
    if (mounted) {
      setState(() {
        _profile = data;
        _loading = false;
      });
    }
  }

  Future<void> _editMember(Map<String, Object?> client) async {
    final nameCtrl = TextEditingController(text: (client['full_name'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (client['phone'] ?? '').toString());
    final waCtrl = TextEditingController(text: (client['whatsapp'] ?? '').toString());
    final addrCtrl = TextEditingController(text: (client['address'] ?? '').toString());
    final notesCtrl = TextEditingController(text: (client['notes'] ?? '').toString());
    String? gender = client['gender']?.toString();
    var isActive = (client['is_active'] as num?)?.toInt() != 0;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('تعديل بيانات العضو', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'الاسم بالكامل *')),
                  const SizedBox(height: 10),
                  TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'رقم الهاتف *')),
                  const SizedBox(height: 10),
                  TextField(controller: waCtrl, decoration: const InputDecoration(labelText: 'واتساب')),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: (gender == 'male' || gender == 'female') ? gender : null,
                    decoration: const InputDecoration(labelText: 'النوع'),
                    items: const [
                      DropdownMenuItem(value: null, child: Text('غير محدد')),
                      DropdownMenuItem(value: 'male', child: Text('ذكر')),
                      DropdownMenuItem(value: 'female', child: Text('أنثى')),
                    ],
                    onChanged: (v) => setLocal(() => gender = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'العنوان')),
                  const SizedBox(height: 10),
                  TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات')),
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
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) return;
                await ref.read(gymRepositoryProvider).updateClient(
                      clientUuid: widget.clientUuid,
                      fullName: nameCtrl.text,
                      phone: phoneCtrl.text,
                      whatsapp: waCtrl.text,
                      gender: gender,
                      address: addrCtrl.text,
                      notes: notesCtrl.text,
                      isActive: isActive,
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('حفظ التعديلات'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _freezeMembership(Map<String, Object?> m) async {
    var from = DateTime.now();
    var to = DateTime.now().add(const Duration(days: 7));
    final notesCtrl = TextEditingController();
    String? err;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('تجميد الاشتراك (${m['code']})', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('من تاريخ'),
                  trailing: Text(from.toIso8601String().substring(0, 10), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    final p = await showDatePicker(context: ctx, initialDate: from, firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (p != null) setLocal(() => from = p);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إلى تاريخ'),
                  trailing: Text(to.toIso8601String().substring(0, 10), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    final p = await showDatePicker(context: ctx, initialDate: to, firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (p != null) setLocal(() => to = p);
                  },
                ),
                TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'سبب التجميد')),
                if (err != null) ...[
                  const SizedBox(height: 8),
                  Text(err!, style: TextStyle(color: ctx.tokens.danger, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                try {
                  await ref.read(gymRepositoryProvider).createFreeze(
                        membershipUuid: m['sync_uuid'].toString(),
                        fromDateIso: from.toIso8601String().substring(0, 10),
                        toDateIso: to.toIso8601String().substring(0, 10),
                        notes: notesCtrl.text,
                      );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  setLocal(() => err = e.toString().replaceFirst('Exception: ', ''));
                }
              },
              child: const Text('تأكيد التجميد'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (_loading || _profile == null) {
      return const AlertDialog(content: SizedBox(width: 400, height: 180, child: Center(child: CircularProgressIndicator())));
    }

    final client = _profile!['client'] as Map<String, Object?>;
    final memberships = (_profile!['memberships'] as List).cast<Map<String, Object?>>();
    final checkIns = (_profile!['check_ins'] as List).cast<Map<String, Object?>>();
    final txs = (_profile!['transactions'] as List).cast<Map<String, Object?>>();

    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((client['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
                Text(
                  '${client['code']} · ${client['phone'] ?? '—'}',
                  style: TextStyle(fontSize: 12, color: t.ink3, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => _editMember(client),
            icon: const Icon(LucideIcons.pencil, size: 14),
            label: const Text('تعديل'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () async {
              final added = await showAddMembershipModal(context, ref, initialClient: client);
              if (added) _load();
            },
            icon: const Icon(LucideIcons.plus, size: 14),
            label: const Text('اشتراك جديد'),
          ),
        ],
      ),
      content: SizedBox(
        width: 780,
        height: 460,
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
              TabBar(
                labelColor: t.ink,
                indicatorColor: t.accent,
                tabs: [
                  Tab(text: 'الاشتراكات (${memberships.length})'),
                  Tab(text: 'سجل الحضور (${checkIns.length})'),
                  Tab(text: 'المعاملات (${txs.length})'),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    // 1. Memberships
                    memberships.isEmpty
                        ? Center(child: Text('لا توجد اشتراكات.', style: TextStyle(color: t.ink3)))
                        : ListView.separated(
                            itemCount: memberships.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final m = memberships[i];
                              final rem = (m['remaining_amount'] as num?)?.toDouble() ?? 0;
                              final status = (m['status'] ?? '').toString();
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: t.paper,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: t.rule),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${m['plan_name'] ?? 'باقة'} (${m['code']})',
                                            style: const TextStyle(fontWeight: FontWeight.w800),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            'من ${m['start_date']} إلى ${m['adjusted_end_date']} · المدرب: ${m['trainer_name'] ?? '—'}',
                                            style: TextStyle(fontSize: 12, color: t.ink2),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          status,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: status == 'active' ? t.success : t.danger,
                                          ),
                                        ),
                                        Text(
                                          rem > 0 ? 'متبقي: ${rem.toStringAsFixed(0)} ج.م' : 'خالص',
                                          style: TextStyle(fontSize: 12, color: rem > 0 ? t.caution : t.ink3),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 8),
                                    if (rem > 0) ...[
                                      TableActionButton(
                                        label: 'تحصيل',
                                        icon: LucideIcons.banknote,
                                        tone: TableActionTone.primary,
                                        onPressed: () async {
                                          final ok = await showCollectBalanceModal(
                                            context,
                                            ref,
                                            membershipUuid: m['sync_uuid'].toString(),
                                            memberName: (client['full_name'] ?? '').toString(),
                                            memberCode: (client['code'] ?? '').toString(),
                                            remainingAmount: rem,
                                          );
                                          if (ok) _load();
                                        },
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    if (status == 'active')
                                      TableActionButton(
                                        label: 'تجميد',
                                        icon: LucideIcons.snowflake,
                                        tone: TableActionTone.neutral,
                                        onPressed: () => _freezeMembership(m),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                    // 2. Check-ins
                    checkIns.isEmpty
                        ? Center(child: Text('لا يوجد سجل حضور.', style: TextStyle(color: t.ink3)))
                        : ListView.builder(
                            itemCount: checkIns.length,
                            itemBuilder: (_, i) {
                              final c = checkIns[i];
                              return ListTile(
                                dense: true,
                                leading: const Icon(LucideIcons.scanLine, size: 16),
                                title: Text((c['check_in_time'] ?? '').toString()),
                                trailing: Text('${c['check_in_method']} · ${c['membership_code'] ?? ''}'),
                              );
                            },
                          ),
                    // 3. Transactions
                    txs.isEmpty
                        ? Center(child: Text('لا توجد معاملات.', style: TextStyle(color: t.ink3)))
                        : ListView.builder(
                            itemCount: txs.length,
                            itemBuilder: (_, i) {
                              final tx = txs[i];
                              final amt = (tx['amount'] as num?)?.toDouble() ?? 0;
                              return ListTile(
                                dense: true,
                                title: Text((tx['notes'] ?? tx['type'] ?? '').toString()),
                                subtitle: Text((tx['transaction_date'] ?? '').toString()),
                                trailing: Text(
                                  '${amt.toStringAsFixed(0)} ج.م',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: amt >= 0 ? t.success : t.danger,
                                  ),
                                ),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
      ],
    );
  }
}
