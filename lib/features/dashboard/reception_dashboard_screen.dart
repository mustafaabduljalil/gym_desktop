import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/features/checkin/checkin_engine.dart';
import 'package:dumbbell_desktop/features/members/membership_modals.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Main Reception Dashboard:
/// - Instant USB Barcode/QR & Manual Check-In (100% offline, ~3ms local write)
/// - Live KPI Scorecards (`Barlow Condensed`)
/// - Quick Register Member + Membership + Receipt 80mm modal
class ReceptionDashboardScreen extends ConsumerStatefulWidget {
  const ReceptionDashboardScreen({super.key});

  @override
  ConsumerState<ReceptionDashboardScreen> createState() => _ReceptionDashboardScreenState();
}

class _ReceptionDashboardScreenState extends ConsumerState<ReceptionDashboardScreen> {
  final _scanCtrl = TextEditingController();
  final _scanFocus = FocusNode();

  Map<String, dynamic> _metrics = {
    'today_checkins': 0,
    'active_members': 0,
    'today_revenue': 0.0,
    'today_expenses': 0.0,
    'recent_checkins': <Map<String, Object?>>[],
  };
  CheckInOutcome? _lastOutcome;
  StreamSubscription<Set<String>>? _dbSub;

  @override
  void initState() {
    super.initState();
    _loadMetrics();
    _dbSub = ref.read(localDatabaseProvider).onTablesChanged.listen((tables) {
      if (tables.any((t) => const {'check_ins', 'memberships', 'transactions', 'clients'}.contains(t))) {
        _loadMetrics();
      }
    });
  }

  @override
  void dispose() {
    _dbSub?.cancel();
    _scanCtrl.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  Future<void> _loadMetrics() async {
    final data = await ref.read(gymRepositoryProvider).getDashboardMetrics();
    if (mounted) setState(() => _metrics = data);
  }

  Future<void> _handleScan(String raw) async {
    if (raw.trim().isEmpty) return;
    final outcome = await ref.read(checkInEngineProvider).checkInByInput(raw);
    _scanCtrl.clear();
    _scanFocus.requestFocus();
    if (mounted) {
      setState(() => _lastOutcome = outcome);
    }
  }

  Future<void> _openQuickRegisterDialog() async {
    await showMemberOnboardingModal(context, ref);
  }

  Future<void> _openAddMembershipDialog() async {
    await showAddMembershipModal(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final currentUser = ref.watch(currentUserProvider);
    final firstName = (currentUser?['name'] ?? 'Admin').toString().trim().split(' ').first;
    final recent = (_metrics['recent_checkins'] as List).cast<Map<String, Object?>>();
    final expiring = (_metrics['expiring_soon'] as List? ?? []).cast<Map<String, Object?>>();
    final dueInst = (_metrics['due_installments'] as List? ?? []).cast<Map<String, Object?>>();
    final todayIn = (_metrics['today_checkins'] as num?)?.toInt() ?? 0;
    final floorOcc = (_metrics['floor_occupancy'] as num?)?.toInt() ?? 0;
    final hourlyMap = (_metrics['hourly_checkins'] as Map?)?.map((k, v) => MapEntry((k as num).toInt(), (v as num).toInt())) ?? <int, int>{};
    final capacity = ((_metrics['branch_capacity'] as num?)?.toInt() ?? 140).clamp(1, 100000);
    final loadPct = (floorOcc / capacity * 100).clamp(0, 100).round();
    final floorStyle = (_metrics['floor_display_style'] ?? 'dial').toString();
    final rev7d = (_metrics['revenue_7d'] as List? ?? []).cast<Map<String, dynamic>>();

    final now = DateTime.now();
    final greeting = now.hour < 12 ? 'صباح الخير' : 'مساء الخير';
    final dateStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Web Header Hero (`Header.tsx` 1:1)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(16)),
                  child: Icon(LucideIcons.dumbbell, size: 26, color: t.ink),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          Text(
                            '$greeting، $firstName',
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: t.ink, letterSpacing: -0.3),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.calendar, size: 13, color: t.ink3),
                                const SizedBox(width: 5),
                                Text(dateStr, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink2)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.clock, size: 13, color: t.ink3),
                                const SizedBox(width: 5),
                                Text(timeStr, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink2)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'إشغال الصالة $loadPct% · ${(_metrics['expiring_count'] as num?)?.toInt() ?? expiring.length} اشتراكات تنتهي قريباً',
                        style: TextStyle(fontSize: 13, color: t.ink3, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _scanFocus.requestFocus(),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                    decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: t.accentInk, shape: BoxShape.circle),
                          child: Icon(LucideIcons.plus, size: 18, color: t.accent),
                        ),
                        const SizedBox(width: 10),
                        Text('تسجيل دخول عضو', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: t.accentInk)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Web Main 2:1 Hero (`FloorPanel` 2/3 + `CheckinsPanel` 1/3)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: DumbbellPanel(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Text('الإشغال الفوري للصالة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(999)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(width: 7, height: 7, decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle)),
                                const SizedBox(width: 7),
                                Text('جهاز الدخول متصل', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink2)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: FloorOccupancyVisual(style: floorStyle, current: floorOcc, capacity: capacity),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            child: Column(
                              children: [
                                _floorMetricPill(context, 'الحمل', '$loadPct%', highlighted: true),
                                const SizedBox(height: 10),
                                _floorMetricPill(context, 'السعة', '$capacity'),
                                const SizedBox(height: 10),
                                _floorMetricPill(context, 'دخول اليوم', '$todayIn'),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Text('خلال اليوم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink2)),
                          const Spacer(),
                          _legendDot(t.ink3, 'فعلي'),
                          const SizedBox(width: 10),
                          _legendDot(t.accent, 'الآن'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: List.generate(16, (i) {
                          final hour = 7 + i;
                          final isNow = now.hour == hour;
                          final maxVal = hourlyMap.values.isEmpty ? 1 : hourlyMap.values.reduce((a, b) => a > b ? a : b).clamp(1, 10000);
                          final val = hourlyMap[hour] ?? 0;
                          final barH = val > 0 ? (6.0 + (val / maxVal) * 24.0).clamp(6.0, 30.0) : (isNow ? 6.0 : 4.0);
                          return Expanded(
                            child: Tooltip(
                              message: '$hour:00 — $val',
                              child: Container(
                                height: 30,
                                margin: EdgeInsets.only(left: i == 15 ? 0 : 4),
                                decoration: BoxDecoration(
                                  color: t.paper,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  height: barH,
                                  decoration: BoxDecoration(
                                    color: isNow ? t.accent : (val > 0 ? t.ink3 : t.rule),
                                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 1,
                child: DumbbellPanel(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Text('أحدث عمليات الدخول', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(999)),
                            child: Text('$todayIn اليوم', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.ink2)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _scanCtrl,
                              focusNode: _scanFocus,
                              autofocus: true,
                              onSubmitted: _handleScan,
                              decoration: const InputDecoration(
                                hintText: 'امسح QR أو اكتب الكود...',
                                prefixIcon: Icon(LucideIcons.qrCode, size: 16),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => _handleScan(_scanCtrl.text),
                            child: const Text('دخول'),
                          ),
                        ],
                      ),
                      if (_lastOutcome != null) ...[
                        const SizedBox(height: 10),
                        _buildOutcomeBanner(context, _lastOutcome!),
                      ],
                      const SizedBox(height: 14),
                      if (recent.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: Text('لا توجد عمليات دخول مسجلة اليوم بعد', style: TextStyle(fontSize: 12.5, color: t.ink3))),
                        )
                      else
                        ...recent.take(5).map((r) {
                          final rem = (r['remaining_amount'] as num?)?.toDouble() ?? 0.0;
                          final timeRaw = (r['check_in_time'] ?? '').toString();
                          final hhmm = timeRaw.length >= 16 ? timeRaw.substring(11, 16) : timeRaw;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(14)),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text((r['full_name'] ?? '—').toString(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                                      Text('${r['code'] ?? '—'} · $hhmm', style: TextStyle(fontSize: 11, color: t.ink3)),
                                    ],
                                  ),
                                ),
                                StatusPill(status: rem > 0 ? 'متبقي ${rem.toStringAsFixed(0)}' : 'active'),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 3. KPI Row + Quick Actions
          Row(
            children: [
              _kpiCard(context, 'الأعضاء النشطين', '${_metrics['active_members']}', LucideIcons.users, t.ink),
              const SizedBox(width: 14),
              _kpiCard(context, 'إيراد اليوم', '${(_metrics['today_revenue'] as double).toStringAsFixed(0)} ج.م', LucideIcons.trendingUp, t.success),
              const SizedBox(width: 14),
              _kpiCard(context, 'مصروفات اليوم', '${(_metrics['today_expenses'] as double).toStringAsFixed(0)} ج.م', LucideIcons.receipt, t.danger),
              const SizedBox(width: 14),
              Expanded(
                child: DumbbellPanel(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: _openQuickRegisterDialog,
                        icon: const Icon(LucideIcons.userPlus, size: 15),
                        label: const Text('تسجيل عضو جديد'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _openAddMembershipDialog,
                        icon: const Icon(LucideIcons.creditCard, size: 15),
                        label: const Text('إضافة / تجديد اشتراك'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 4. Follow-ups + 7-Day Revenue
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: DumbbellPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('اشتراكات تنتهي خلال 7 أيام', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 10),
                      if (expiring.isEmpty)
                        Text('لا توجد اشتراكات قاربت على الانتهاء.', style: TextStyle(fontSize: 12, color: t.ink3))
                      else
                        ...expiring.take(5).map((e) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Expanded(child: Text('${e['full_name']} (${e['plan_name'] ?? 'باقة'})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                                  StatusPill(status: (e['adjusted_end_date'] ?? '').toString()),
                                ],
                              ),
                            )),
                      const SizedBox(height: 16),
                      const Text('أقساط ومتبقي مستحق التحصيل', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      if (dueInst.isEmpty)
                        Text('لا توجد أقساط مستحقة حالياً.', style: TextStyle(fontSize: 12, color: t.ink3))
                      else
                        ...dueInst.take(5).map((d) {
                          final rem = (d['remaining_amount'] as num?)?.toDouble() ?? 0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${d['full_name']} · ${rem.toStringAsFixed(0)} ج.م',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text((d['due_date'] ?? '—').toString(), style: TextStyle(fontSize: 11, color: t.ink3)),
                                const SizedBox(width: 8),
                                TableActionButton(
                                  label: 'تحصيل',
                                  icon: LucideIcons.banknote,
                                  tone: TableActionTone.primary,
                                  onPressed: () => showCollectBalanceModal(
                                    context,
                                    ref,
                                    membershipUuid: d['membership_uuid'].toString(),
                                    memberName: (d['full_name'] ?? '').toString(),
                                    memberCode: (d['client_code'] ?? '').toString(),
                                    remainingAmount: rem,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: DumbbellPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('إيرادات آخر 7 أيام (ج.م)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 12),
                      Revenue7DaysChart(days: rev7d),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _floorMetricPill(BuildContext context, String label, String value, {bool highlighted = false}) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      decoration: BoxDecoration(
        color: highlighted ? t.accent : t.paper,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: highlighted ? t.accentInk : t.ink3,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: DumbbellTheme.scoreStyle(
              context,
              fontSize: 22,
              color: highlighted ? t.accentInk : t.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 6, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _kpiCard(BuildContext context, String label, String value, IconData icon, Color valueColor) {
    final t = context.tokens;
    return Expanded(
      child: DumbbellPanel(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: t.ink3, fontWeight: FontWeight.w700)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(color: t.paper, borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 15, color: t.ink2),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(value, style: DumbbellTheme.scoreStyle(context, fontSize: 32, color: valueColor)),
          ],
        ),
      ),
    );
  }

  Widget _buildOutcomeBanner(BuildContext context, CheckInOutcome o) {
    final t = context.tokens;
    final (Color color, IconData icon) = switch (o.verdict) {
      CheckInVerdict.allowed => (t.success, LucideIcons.circleCheck),
      CheckInVerdict.allowedWithDebt => (t.caution, LucideIcons.triangleAlert),
      CheckInVerdict.limitExceeded || CheckInVerdict.denied || CheckInVerdict.notFound => (t.danger, LucideIcons.circleX),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 1.5),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.title, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 14)),
                Text(o.subtitle, style: TextStyle(color: t.ink2, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
