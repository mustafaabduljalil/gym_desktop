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
    String activeTitle = 'لوحة التحكم';
    bool found = false;
    for (final s in sections) {
      if (s.id == _activeKey && s.page != null) {
        activePage = s.page!;
        activeTitle = s.label;
        found = true;
        break;
      }
      for (final sub in s.subItems) {
        if (sub.key == _activeKey) {
          activePage = sub.page;
          activeTitle = sub.label;
          found = true;
          break;
        }
      }
      if (found) break;
    }

    return Scaffold(
      backgroundColor: t.side,
      body: Row(
        children: [
          DumbbellSidebar(
            sections: sections,
            activeKey: found ? _activeKey : 'dashboard',
            onSelectKey: (k) => setState(() => _activeKey = k),
          ),

          // Main Content Stage (Signature Web Rounded Stage Shell)
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(10),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: t.stage,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                children: [
                  Container(
                    height: 62,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    decoration: BoxDecoration(
                      color: t.sheet,
                      border: Border(bottom: BorderSide(color: t.rule)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          activeTitle,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        ValueListenableBuilder<SyncHealthSnapshot>(
                          valueListenable: syncEngine.health,
                          builder: (context, snap, _) => _SyncStatusPill(
                            snapshot: snap,
                            onTap: canAccess('sync') ? () => setState(() => _activeKey = 'sync') : () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: activePage),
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
