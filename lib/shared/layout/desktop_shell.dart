import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/sync/background_sync_engine.dart';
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
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Main Desktop App Shell mirroring Dumbbell's exact Web Design System:
/// Matte-black `#0B0B0B` sidebar, `#FFD400` active indicator, Live Non-Blocking Sync Pill.
class DesktopShell extends ConsumerStatefulWidget {
  const DesktopShell({super.key});

  @override
  ConsumerState<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<DesktopShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final gymName = ref.watch(gymNameProvider);
    final mode = ref.watch(desktopModeProvider);
    final themeMode = ref.watch(themeModeProvider);
    final syncEngine = ref.watch(syncEngineProvider);

    final pages = const [
      ReceptionDashboardScreen(),
      MembersScreen(),
      InvitationsScreen(),
      LeadsScreen(),
      MembershipsScreen(),
      PlansScreen(),
      CategoriesScreen(),
      FreezesScreen(),
      AttendanceLogScreen(),
      WorkoutAndExercisesScreen(),
      NutritionAndMealsScreen(),
      TeamScreen(),
      StaffAttendanceScreen(),
      WorkTimesScreen(),
      VacationsScreen(),
      CashAdvancesAndPenaltiesScreen(),
      FinanceScreen(),
      ExpenseCategoriesScreen(),
      BranchesScreen(),
      ReportsScreen(),
      SettingsScreen(),
      SyncAndBackupScreen(),
    ];

    final navItems = [
      (group: 'الرئيسية', icon: LucideIcons.layoutDashboard, label: 'لوحة التحكم والاستقبال'),
      (group: 'التشغيل', icon: LucideIcons.users, label: 'جميع الأعضاء'),
      (group: 'التشغيل', icon: LucideIcons.ticket, label: 'الدعوات'),
      (group: 'التشغيل', icon: LucideIcons.phoneCall, label: 'العملاء المحتملون'),
      (group: 'التشغيل', icon: LucideIcons.idCard, label: 'جميع الاشتراكات'),
      (group: 'التشغيل', icon: LucideIcons.tags, label: 'الباقات والأسعار'),
      (group: 'التشغيل', icon: LucideIcons.badgePercent, label: 'فئات الاشتراكات'),
      (group: 'التشغيل', icon: LucideIcons.snowflake, label: 'طلبات التجميد'),
      (group: 'التشغيل', icon: LucideIcons.scanLine, label: 'الحضور والبوابة'),
      (group: 'التشغيل', icon: LucideIcons.dumbbell, label: 'برامج التمرين والتمارين'),
      (group: 'التشغيل', icon: LucideIcons.apple, label: 'التغذية والوجبات'),
      (group: 'الفريق والموارد البشرية', icon: LucideIcons.userCog, label: 'الفريق والمدربون'),
      (group: 'الفريق والموارد البشرية', icon: LucideIcons.fingerprint, label: 'حضور الموظفين'),
      (group: 'الفريق والموارد البشرية', icon: LucideIcons.calendarClock, label: 'جدول الورديات'),
      (group: 'الفريق والموارد البشرية', icon: LucideIcons.calendarRange, label: 'الإجازات'),
      (group: 'الفريق والموارد البشرية', icon: LucideIcons.banknote, label: 'السلف والجزاءات'),
      (group: 'المالية', icon: LucideIcons.wallet, label: 'الخزنة والمصروفات'),
      (group: 'المالية', icon: LucideIcons.coins, label: 'فئات المصروفات'),
      (group: 'الإدارة', icon: LucideIcons.building2, label: 'الفروع'),
      (group: 'الإدارة', icon: LucideIcons.barChart3, label: 'التقارير والرواتب'),
      (group: 'النظام', icon: LucideIcons.settings, label: 'الإعدادات'),
      (group: 'النظام', icon: LucideIcons.shieldCheck, label: mode == 'sync' ? 'التزامن والباك أب' : 'النسخ الاحتياطي والترخيص'),
    ];

    return Scaffold(
      backgroundColor: t.paper,
      body: Row(
        children: [
          // Signature Matte-Black Sidebar (#0B0B0B)
          Container(
            width: 248,
            decoration: BoxDecoration(
              color: t.side,
              border: Border(left: BorderSide(color: t.sideRule)),
            ),
            child: Column(
              children: [
                // Brand Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/images/logo.png',
                          width: 38,
                          height: 38,
                          errorBuilder: (_, __, ___) => Container(
                            width: 38,
                            height: 38,
                            color: t.accent,
                            alignment: Alignment.center,
                            child: Text('D', style: TextStyle(fontWeight: FontWeight.w900, color: t.accentInk)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              gymName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: t.sideInk, fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            Text(
                              mode == 'sync' ? 'Offline + Sync' : 'Standalone Offline',
                              style: TextStyle(color: t.accent, fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.sideRule),

                // Grouped Navigation Rail (matching Web Sidebar)
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: navItems.length,
                    itemBuilder: (context, idx) {
                      final active = _selectedIndex == idx;
                      final item = navItems[idx];
                      final showGroup = idx == 0 || navItems[idx - 1].group != item.group;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showGroup)
                            Padding(
                              padding: EdgeInsets.fromLTRB(12, idx == 0 ? 4 : 14, 12, 6),
                              child: Text(
                                item.group,
                                style: TextStyle(
                                  color: t.sideInk.withValues(alpha: 0.45),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setState(() => _selectedIndex = idx),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: active ? t.accent : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  children: [
                                    Icon(item.icon, size: 17, color: active ? t.accentInk : t.sideInk.withValues(alpha: 0.75)),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        style: TextStyle(
                                          color: active ? t.accentInk : t.sideInk.withValues(alpha: 0.9),
                                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

                // Theme Switcher & Encrypted DB Badge
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.lock, size: 14, color: t.accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'SQLCipher AES-256 • WAL',
                                style: TextStyle(color: t.sideInk.withValues(alpha: 0.8), fontSize: 11, fontFamily: 'monospace'),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: t.sideInk,
                            side: BorderSide(color: t.sideRule),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                          onPressed: () {
                            ref.read(themeModeProvider.notifier).state =
                                themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
                          },
                          icon: Icon(themeMode == ThemeMode.dark ? LucideIcons.sun : LucideIcons.moon, size: 16),
                          label: Text(themeMode == ThemeMode.dark ? 'الوضع النهاري' : 'الوضع الليلي', style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Main Content Stage
          Expanded(
            child: Column(
              children: [
                // Topbar with Live Non-Blocking Sync Status Pill
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(
                    color: t.sheet,
                    border: Border(bottom: BorderSide(color: t.rule)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        navItems[_selectedIndex].label,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      ValueListenableBuilder<SyncHealthSnapshot>(
                        valueListenable: syncEngine.health,
                        builder: (context, snap, _) => _SyncStatusPill(
                          snapshot: snap,
                          onTap: () => setState(() => _selectedIndex = 3),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: pages[_selectedIndex]),
              ],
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
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: t.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: t.rule),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 9, height: 9, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            if (snapshot.pendingConflicts > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: t.danger, borderRadius: BorderRadius.circular(999)),
                child: Text('${snapshot.pendingConflicts}', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
