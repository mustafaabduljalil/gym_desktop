import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/members/member_profile_modal.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/pagination_bar.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Instant FTS5 Member Search (< 5ms across 50,000+ members) — 100% Offline.
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({super.key});

  @override
  ConsumerState<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends ConsumerState<MembersScreen> {
  final _searchCtrl = TextEditingController();
  int _page = 1;
  int _pageSize = 10;
  List<Map<String, Object?>> _members = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _search('');
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.contains('clients') || tables.contains('memberships')) {
        _search(_searchCtrl.text);
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q, {bool resetPage = true}) async {
    if (resetPage) _page = 1;
    final rows = await ref.read(gymRepositoryProvider).searchMembers(
          q,
          limit: _pageSize,
          offset: (_page - 1) * _pageSize,
        );
    if (mounted) setState(() => _members = rows);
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
                  onChanged: _search,
                  decoration: const InputDecoration(
                    hintText: 'بحث فوري بالاسم أو الكود أو رقم الهاتف (FTS5)...',
                    prefixIcon: Icon(LucideIcons.search, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () => showAddMembershipModal(context, ref),
                icon: const Icon(LucideIcons.creditCard, size: 16),
                label: const Text('إضافة اشتراك'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => showMemberOnboardingModal(context, ref),
                icon: const Icon(LucideIcons.userPlus, size: 16),
                label: const Text('عضو جديد'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: DumbbellTableShell(
              isEmpty: _members.isEmpty,
              emptyText: 'لا يوجد أعضاء مطابقون.',
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('العضو')),
                  DataColumn(label: Text('الهاتف')),
                  DataColumn(label: Text('الباقة')),
                  DataColumn(label: Text('الحالة')),
                  DataColumn(label: Text('ينتهي في')),
                  DataColumn(label: Text('المتبقي')),
                  DataColumn(label: Text('إجراءات')),
                ],
                rows: _members.map((m) {
                  final status = (m['latest_status'] ?? '—').toString();
                  final rem = (m['latest_remaining'] as num?)?.toDouble() ?? 0.0;
                  final memUuid = m['latest_membership_uuid']?.toString();
                  final clientUuid = m['sync_uuid']?.toString() ?? '';
                  final fullName = (m['full_name'] ?? '').toString();
                  final code = (m['code'] ?? '').toString();
                  final initial = fullName.trim().isNotEmpty ? fullName.trim().substring(0, 1).toUpperCase() : '?';
                  return DataRow(cells: [
                    DataCell(
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: clientUuid.isNotEmpty ? () => showMemberProfileModal(context, ref, clientUuid) : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: t.paper,
                                shape: BoxShape.circle,
                                border: Border.all(color: t.rule),
                              ),
                              child: Text(initial, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: t.ink2)),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(fullName, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: t.ink)),
                                if (code.isNotEmpty)
                                  Text(code, style: TextStyle(fontSize: 11, color: t.ink3, fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(Text((m['phone'] ?? '—').toString(), style: TextStyle(color: t.ink2))),
                    DataCell(Text((m['latest_plan_name'] ?? '—').toString(), style: TextStyle(fontWeight: FontWeight.w700, color: t.ink))),
                    DataCell(StatusPill(status: status)),
                    DataCell(Text((m['latest_end_date'] ?? '—').toString(), style: TextStyle(color: t.ink2))),
                    DataCell(
                      rem > 0
                          ? Text('${rem.toStringAsFixed(0)} ج.م', style: TextStyle(fontWeight: FontWeight.w800, color: t.danger))
                          : Text('خالص', style: TextStyle(fontWeight: FontWeight.w700, color: t.success)),
                    ),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TableActionButton(
                          label: 'اشتراك / تجديد',
                          icon: LucideIcons.idCard,
                          tone: TableActionTone.neutral,
                          onPressed: () => showAddMembershipModal(context, ref, initialClient: m),
                        ),
                        if (rem > 0 && memUuid != null && memUuid.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          TableActionButton(
                            label: 'تحصيل',
                            icon: LucideIcons.banknote,
                            tone: TableActionTone.primary,
                            onPressed: () => showCollectBalanceModal(
                              context,
                              ref,
                              membershipUuid: memUuid,
                              memberName: fullName,
                              memberCode: code,
                              remainingAmount: rem,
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
            itemCount: _members.length,
            onPageSizeChanged: (s) {
              setState(() {
                _pageSize = s;
                _page = 1;
              });
              _search(_searchCtrl.text);
            },
            onPageChanged: (p) {
              setState(() => _page = p);
              _search(_searchCtrl.text, resetPage: false);
            },
          ),
        ],
      ),
    );
  }
}
