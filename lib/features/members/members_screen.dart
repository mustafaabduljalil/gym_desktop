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
  String _statusFilter = 'all';
  List<Map<String, Object?>> _members = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _search('');
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.contains('clients') || tables.contains('memberships')) {
        _search(_searchCtrl.text, resetPage: false);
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

  List<Map<String, Object?>> get _filteredMembers {
    if (_statusFilter == 'all') return _members;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final in7 = DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10);
    return _members.where((m) {
      final st = (m['latest_status'] ?? '').toString().toLowerCase();
      final end = (m['latest_end_date'] ?? '').toString();
      if (_statusFilter == 'active') return st == 'active' && (end.isEmpty || end.compareTo(today) >= 0);
      if (_statusFilter == 'ending') return st == 'active' && end.isNotEmpty && end.compareTo(today) >= 0 && end.compareTo(in7) <= 0;
      if (_statusFilter == 'expired') return st == 'expired' || (end.isNotEmpty && end.compareTo(today) < 0);
      if (_statusFilter == 'frozen') return st == 'frozen';
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final rows = _filteredMembers;

    Widget filterPill(String key, String label) {
      final active = _statusFilter == key;
      return InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _statusFilter = key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: active ? t.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w800 : FontWeight.w700,
              color: active ? t.accentInk : t.ink2,
            ),
          ),
        ),
      );
    }

    final tableHeader = Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('كل الأعضاء', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: () => showMemberOnboardingModal(context, ref),
              icon: const Icon(LucideIcons.userPlus, size: 15),
              label: const Text('عضو جديد'),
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
                onChanged: _search,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'الاسم أو الهاتف أو الكود...',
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
                  filterPill('all', 'الكل'),
                  filterPill('active', 'نشط'),
                  filterPill('ending', 'ينتهي قريباً'),
                  filterPill('expired', 'منتهي'),
                  filterPill('frozen', 'مجمد'),
                ],
              ),
            ),
          ],
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DumbbellTableShell(
              header: tableHeader,
              isEmpty: rows.isEmpty,
              emptyText: 'لا يوجد أعضاء مطابقون.',
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('العضو')),
                  DataColumn(label: Text('الباقة')),
                  DataColumn(label: Text('الحالة')),
                  DataColumn(label: Text('ينتهي في')),
                  DataColumn(label: Text('المتبقي')),
                  DataColumn(label: Text('')),
                ],
                rows: rows.map((m) {
                  final rawStatus = (m['latest_status'] ?? '—').toString();
                  final endStr = (m['latest_end_date'] ?? '').toString();
                  final todayStr = DateTime.now().toIso8601String().substring(0, 10);
                  final in7Str = DateTime.now().add(const Duration(days: 7)).toIso8601String().substring(0, 10);
                  final status = (rawStatus.toLowerCase() == 'active' && endStr.isNotEmpty && endStr.compareTo(todayStr) >= 0 && endStr.compareTo(in7Str) <= 0)
                      ? 'ending'
                      : rawStatus;
                  final rem = (m['latest_remaining'] as num?)?.toDouble() ?? 0.0;
                  final memUuid = m['latest_membership_uuid']?.toString();
                  final clientUuid = m['sync_uuid']?.toString() ?? '';
                  final fullName = (m['full_name'] ?? '').toString();
                  final phone = (m['phone'] ?? '').toString();
                  final code = (m['code'] ?? '').toString();
                  final planName = (m['latest_plan_name'] ?? '—').toString();
                  final subtitle = [if (phone.isNotEmpty) phone, if (code.isNotEmpty) code].join(' · ');
                  return DataRow(cells: [
                    DataCell(
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: clientUuid.isNotEmpty ? () => showMemberProfileModal(context, ref, clientUuid) : null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: t.paper, shape: BoxShape.circle),
                              child: Icon(LucideIcons.user, size: 17, color: t.ink3),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(fullName, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: t.ink)),
                                if (subtitle.isNotEmpty)
                                  Text(subtitle, style: TextStyle(fontSize: 11, color: t.ink3, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(
                      Text.rich(
                        TextSpan(
                          text: planName,
                          style: TextStyle(fontWeight: FontWeight.w700, color: t.ink),
                          children: [
                            if (rem > 0)
                              TextSpan(
                                text: ' · أقساط',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: t.ink3),
                              ),
                          ],
                        ),
                      ),
                    ),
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
                        if (rem > 0 && memUuid != null && memUuid.isNotEmpty) ...[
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
                          const SizedBox(width: 6),
                        ],
                        Tooltip(
                          message: 'ملف العضو',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: clientUuid.isNotEmpty ? () => showMemberProfileModal(context, ref, clientUuid) : null,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(color: t.paper, shape: BoxShape.circle),
                              child: Icon(LucideIcons.userCheck, size: 15, color: t.ink2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        PopupMenuButton<String>(
                          tooltip: 'المزيد',
                          onSelected: (v) {
                            if (v == 'renew') {
                              showAddMembershipModal(context, ref, initialClient: m);
                            } else if (v == 'profile' && clientUuid.isNotEmpty) {
                              showMemberProfileModal(context, ref, clientUuid);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'renew', child: Text('اشتراك / تجديد')),
                            PopupMenuItem(value: 'profile', child: Text('عرض الملف الشخصي')),
                          ],
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(color: t.paper, shape: BoxShape.circle),
                            child: Icon(LucideIcons.ellipsis, size: 15, color: t.ink2),
                          ),
                        ),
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
