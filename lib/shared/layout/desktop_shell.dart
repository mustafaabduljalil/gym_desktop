import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/sync/background_sync_engine.dart';
import 'package:dumbbell_desktop/features/admin/activity_logs_screen.dart';
import 'package:dumbbell_desktop/features/admin/branches_and_settings_screens.dart';
import 'package:dumbbell_desktop/features/checkin/attendance_log_screen.dart';
import 'package:dumbbell_desktop/features/dashboard/reception_dashboard_screen.dart';
import 'package:dumbbell_desktop/features/finance/expense_categories_screen.dart';
import 'package:dumbbell_desktop/features/finance/finance_screen.dart';
import 'package:dumbbell_desktop/features/members/invitations_and_leads_screens.dart';
import 'package:dumbbell_desktop/features/members/member_profile_modal.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/features/members/members_screen.dart';
import 'package:dumbbell_desktop/features/memberships/memberships_and_plans_screen.dart';
import 'package:dumbbell_desktop/features/pt_nutrition/pt_nutrition_and_worktime_screens.dart';
import 'package:dumbbell_desktop/features/reports/reports_screen.dart';
import 'package:dumbbell_desktop/features/sync_center/sync_and_backup_screen.dart';
import 'package:dumbbell_desktop/features/team/team_and_hr_screens.dart';
import 'package:dumbbell_desktop/shared/layout/dumbbell_sidebar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Main Desktop App Shell mirroring Dumbbell's exact Web Design System:
/// Matte-black `#0B0B0B` 3-mode Sidebar, `#FFD400` active indicator, Rounded `28px` Stage, Live Sync Pill.
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  String _activeKey = 'dashboard';
  final Map<String, Widget> _visitedPages = {};

  Future<void> _openQuickMemberSearch() async {
    final ctrl = TextEditingController();
    List<Map<String, Object?>> hits = [];
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('بحث سريع عن عضو', style: TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'اكتب الاسم أو الهاتف أو الكود...',
                    prefixIcon: Icon(LucideIcons.search, size: 17),
                  ),
                  onChanged: (q) async {
                    final rows = await ref.read(gymRepositoryProvider).searchMembers(q, limit: 8);
                    setLocal(() => hits = rows);
                  },
                ),
                const SizedBox(height: 12),
                if (hits.isNotEmpty)
                  SizedBox(
                    height: 240,
                    child: ListView.separated(
                      itemCount: hits.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: ctx.tokens.rule),
                      itemBuilder: (_, i) {
                        final m = hits[i];
                        return ListTile(
                          dense: true,
                          title: Text((m['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${m['code'] ?? ''} · ${m['phone'] ?? ''}'),
                          trailing: const Icon(LucideIcons.chevronLeft, size: 16),
                          onTap: () {
                            Navigator.pop(ctx);
                            showMemberProfileModal(context, ref, m['sync_uuid'].toString());
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final mode = ref.watch(desktopModeProvider);
    final syncEngine = ref.watch(syncEngineProvider);
    final currentUser = ref.watch(currentUserProvider);
    final deviceBranchUuid = ref.watch(deviceBranchUuidProvider);
    final isBranchScoped = (deviceBranchUuid != null && deviceBranchUuid.isNotEmpty) ||
        (currentUser?['branch_uuid']?.toString().isNotEmpty == true);

    final rawRoles = (currentUser?['role_names'] ?? '').toString().toLowerCase();
    final isAdminOrManager = rawRoles.contains('admin') ||
        rawRoles.contains('manager') ||
        rawRoles.contains('owner');
    final isCoach = rawRoles.contains('coach') || rawRoles.contains('trainer');
    final isSales = rawRoles.contains('sales');
    final isReception = rawRoles.contains('reception');

    bool canAccess(String key) {
      if (key == 'branches' && isBranchScoped) return false;
      if (isAdminOrManager) return true;
      if (key == 'dashboard' || key == 'members' || key == 'worktimes' || key == 'staff_att') return true;
      if (isReception) {
        return const {
          'invitations',
          'leads',
          'memberships',
          'freezes',
          'attendance',
          'finance',
        }.contains(key);
      }
      if (isCoach) {
        return const {'attendance', 'pt', 'nutrition'}.contains(key);
      }
      if (isSales) {
        return const {'invitations', 'leads', 'memberships', 'plans', 'categories'}.contains(key);
      }
      return false;
    }

    List<SidebarSubItem> filterSubs(List<SidebarSubItem> items) =>
        items.where((i) => canAccess(i.key)).toList();

    final rawSections = <SidebarSection>[
      const SidebarSection(
        id: 'dashboard',
        group: 'الرئيسية',
        label: 'لوحة التحكم',
        icon: LucideIcons.layoutDashboard,
        page: ReceptionDashboardScreen(),
      ),
      SidebarSection(
        id: 'members_sec',
        group: 'التشغيل',
        label: 'الأعضاء',
        icon: LucideIcons.users,
        subItems: filterSubs(const [
          SidebarSubItem(key: 'members', label: 'جميع الأعضاء', icon: LucideIcons.users, page: MembersScreen()),
          SidebarSubItem(key: 'invitations', label: 'الدعوات', icon: LucideIcons.ticket, page: InvitationsScreen()),
          SidebarSubItem(key: 'leads', label: 'العملاء المحتملون', icon: LucideIcons.phoneCall, page: LeadsScreen()),
        ]),
      ),
      SidebarSection(
        id: 'plans_sec',
        group: 'التشغيل',
        label: 'الاشتراكات والباقات',
        icon: LucideIcons.idCard,
        subItems: filterSubs(const [
          SidebarSubItem(key: 'memberships', label: 'جميع الاشتراكات', icon: LucideIcons.idCard, page: MembershipsScreen()),
          SidebarSubItem(key: 'plans', label: 'الباقات والأسعار', icon: LucideIcons.tags, page: PlansScreen()),
          SidebarSubItem(key: 'categories', label: 'فئات الاشتراكات', icon: LucideIcons.badgePercent, page: CategoriesScreen()),
          SidebarSubItem(key: 'freezes', label: 'طلبات التجميد', icon: LucideIcons.snowflake, page: FreezesScreen()),
        ]),
      ),
      if (canAccess('attendance'))
        const SidebarSection(
          id: 'attendance',
          group: 'التشغيل',
          label: 'الحضور والبوابة',
          icon: LucideIcons.scanLine,
          page: AttendanceLogScreen(),
        ),
      if (canAccess('pt'))
        const SidebarSection(
          id: 'pt',
          group: 'التشغيل',
          label: 'برامج التمرين',
          icon: LucideIcons.dumbbell,
          page: WorkoutAndExercisesScreen(),
        ),
      if (canAccess('nutrition'))
        const SidebarSection(
          id: 'nutrition',
          group: 'التشغيل',
          label: 'التغذية والوجبات',
          icon: LucideIcons.apple,
          page: NutritionAndMealsScreen(),
        ),
      SidebarSection(
        id: 'team_sec',
        group: 'الفريق',
        label: 'الفريق والـ HR',
        icon: LucideIcons.userCog,
        subItems: filterSubs(const [
          SidebarSubItem(key: 'team', label: 'الفريق والمدربون', icon: LucideIcons.userCog, page: TeamScreen()),
          SidebarSubItem(key: 'staff_att', label: 'حضور الموظفين', icon: LucideIcons.fingerprint, page: StaffAttendanceScreen()),
          SidebarSubItem(key: 'worktimes', label: 'جدول الورديات', icon: LucideIcons.calendarClock, page: WorkTimesScreen()),
          SidebarSubItem(key: 'vacations', label: 'الإجازات', icon: LucideIcons.calendarRange, page: VacationsScreen()),
          SidebarSubItem(key: 'advances', label: 'السلف والجزاءات', icon: LucideIcons.banknote, page: CashAdvancesAndPenaltiesScreen()),
        ]),
      ),
      SidebarSection(
        id: 'finance_sec',
        group: 'المالية',
        label: 'المالية والخزنة',
        icon: LucideIcons.wallet,
        subItems: filterSubs(const [
          SidebarSubItem(key: 'finance', label: 'الخزنة والمصروفات', icon: LucideIcons.fileText, page: FinanceScreen()),
          SidebarSubItem(key: 'exp_cats', label: 'فئات المصروفات', icon: LucideIcons.coins, page: ExpenseCategoriesScreen()),
        ]),
      ),
      if (canAccess('branches'))
        const SidebarSection(
          id: 'branches',
          group: 'الإدارة',
          label: 'الفروع',
          icon: LucideIcons.building2,
          page: BranchesScreen(),
        ),
      if (canAccess('reports'))
        const SidebarSection(
          id: 'reports',
          group: 'الإدارة',
          label: 'التقارير والرواتب',
          icon: LucideIcons.barChart3,
          page: ReportsScreen(),
        ),
      SidebarSection(
        id: 'system_sec',
        group: 'الإدارة',
        label: 'النظام والإعدادات',
        icon: LucideIcons.settings,
        subItems: filterSubs([
          const SidebarSubItem(key: 'activity_logs', label: 'سجل النشاطات', icon: LucideIcons.clipboardList, page: ActivityLogsScreen()),
          SidebarSubItem(
            key: 'sync',
            label: mode == 'sync' ? 'التزامن والباك أب' : 'النسخ الاحتياطي والترخيص',
            icon: LucideIcons.shieldCheck,
            page: const SyncAndBackupScreen(),
          ),
          const SidebarSubItem(key: 'settings', label: 'الإعدادات', icon: LucideIcons.settings, page: SettingsScreen()),
        ]),
      ),
    ];

    final sections = rawSections.where((s) => s.page != null || s.subItems.isNotEmpty).toList();

    Widget activePage = const ReceptionDashboardScreen();
    bool found = false;
    for (final s in sections) {
      if (s.id == _activeKey && s.page != null) {
        activePage = s.page!;
        found = true;
        break;
      }
      for (final sub in s.subItems) {
        if (sub.key == _activeKey) {
          activePage = sub.page;
          found = true;
          break;
        }
      }
      if (found) break;
    }

    final resolvedKey = found ? _activeKey : 'dashboard';
    _visitedPages.putIfAbsent(resolvedKey, () => RepaintBoundary(child: activePage));

    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      backgroundColor: t.paper,
      body: Row(
        children: [
          RepaintBoundary(
            child: DumbbellSidebar(
              sections: sections,
              activeKey: resolvedKey,
              onSelectKey: (k) => setState(() => _activeKey = k),
            ),
          ),

          // Main Content Stage (Exact Web rounded-[36px] bg-stage)
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 0, 12),
              decoration: BoxDecoration(
                color: t.stage,
                borderRadius: BorderRadius.circular(36),
              ),
              child: Column(
                children: [
                  // Exact Web Topbar (`Screenshot`: wide search pill + circular `t.sheet` icon pills + `⋮` sidebar mode + user avatar)
                  Container(
                    height: 76,
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    color: t.stage,
                    child: Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: _openQuickMemberSearch,
                          child: Container(
                            width: 310,
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: t.sheet,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              children: [
                                Icon(LucideIcons.search, size: 15, color: t.ink3),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'بحث في الصفحات أو الأعضاء...',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: t.ink3, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: t.paper,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text('⌘ K', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: t.ink3)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        ValueListenableBuilder<SyncHealthSnapshot>(
                          valueListenable: syncEngine.health,
                          builder: (context, snap, _) => _SyncStatusPill(
                            snapshot: snap,
                            onTap: canAccess('sync') ? () => setState(() => _activeKey = 'sync') : () {},
                          ),
                        ),
                        const SizedBox(width: 8),
                        PopupMenuButton<String>(
                          tooltip: 'وضع القائمة الجانبية',
                          onSelected: (v) async {
                            ref.read(sidebarModeProvider.notifier).state = v;
                            await ref.read(localDatabaseProvider).setState('sidebar_mode', v);
                          },
                          itemBuilder: (_) {
                            final curMode = ref.read(sidebarModeProvider);
                            return [
                              CheckedPopupMenuItem(value: 'collapsed', checked: curMode == 'collapsed', child: const Text('أيقونات فقط')),
                              CheckedPopupMenuItem(value: 'hover', checked: curMode == 'hover', child: const Text('تُفتح عند المرور')),
                              CheckedPopupMenuItem(value: 'expanded', checked: curMode == 'expanded', child: const Text('مفتوحة دائماً')),
                            ];
                          },
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: t.sheet, shape: BoxShape.circle),
                            child: Icon(LucideIcons.ellipsisVertical, size: 17, color: t.ink2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: themeMode == ThemeMode.dark ? 'الوضع النهاري' : 'الوضع الليلي',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              ref.read(themeModeProvider.notifier).state =
                                  themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
                            },
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: t.sheet, shape: BoxShape.circle),
                              child: Icon(
                                themeMode == ThemeMode.dark ? LucideIcons.sun : LucideIcons.moon,
                                size: 17,
                                color: t.ink2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'تسجيل عضو جديد',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => showMemberOnboardingModal(context, ref),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(color: t.sheet, shape: BoxShape.circle),
                              child: Icon(LucideIcons.plus, size: 18, color: t.ink2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Builder(
                          builder: (context) {
                            final name = (currentUser?['name'] ?? 'Admin').toString().trim();
                            final initial = name.isNotEmpty ? name.substring(0, 1).toUpperCase() : 'A';
                            return Container(
                              height: 42,
                              padding: const EdgeInsets.fromLTRB(12, 3, 4, 3),
                              decoration: BoxDecoration(
                                color: t.sheet.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                                    child: Center(
                                      child: Text(initial, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: t.accentInk)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('أهلاً،', style: TextStyle(fontSize: 10, color: t.ink3, height: 1.1)),
                                      Text(name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink, height: 1.15)),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: _visitedPages.keys.toList().indexOf(resolvedKey),
                      children: _visitedPages.values.toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncStatusPill extends StatelessWidget {
  const _SyncStatusPill({required this.snapshot, required this.onTap});

  final SyncHealthSnapshot snapshot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    final (Color dot, String label) = switch (snapshot.state) {
      SyncConnectionState.onlineSynced => (t.success, 'متصل ومتزامن'),
      SyncConnectionState.syncing => (t.caution, 'جاري المزامنة (${snapshot.pendingOutbox})'),
      SyncConnectionState.offline || SyncConnectionState.error => (
          t.danger,
          snapshot.pendingOutbox > 0
              ? 'أوفلاين — محفوظ محلياً (${snapshot.pendingOutbox})'
              : 'وضع الأوفلاين — محفوظ محلياً'
        ),
      SyncConnectionState.standalone => (t.ink3, 'نسخة مستقلة (أوفلاين 100%)'),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: t.paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: t.rule),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink2)),
          ],
        ),
      ),
    );
  }
}
