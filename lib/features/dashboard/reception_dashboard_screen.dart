import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/printing/receipt_80mm_service.dart';
import 'package:dumbbell_desktop/features/checkin/checkin_engine.dart';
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
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final totalCtrl = TextEditingController(text: '1000');
    final paidCtrl = TextEditingController(text: '1000');
    final daysCtrl = TextEditingController(text: '30');

    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل عضو + اشتراك سريع (أوفلاين)', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم العضو بالكامل')),
              const SizedBox(height: 10),
              TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'رقم الهاتف')),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: TextField(controller: totalCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'إجمالي الاشتراك'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: paidCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدفوع الآن'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: daysCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المدة (يوم)'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final res = await ref.read(gymRepositoryProvider).quickRegisterMember(
                    fullName: nameCtrl.text,
                    phone: phoneCtrl.text,
                    totalPrice: double.tryParse(totalCtrl.text) ?? 0,
                    paidNow: double.tryParse(paidCtrl.text) ?? 0,
                    durationDays: int.tryParse(daysCtrl.text) ?? 30,
                  );
              if (ctx.mounted) Navigator.pop(ctx, res);
            },
            child: const Text('حفظ وتسجيل الخزنة'),
          ),
        ],
      ),
    );

    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تسجيل العضو بكود ${saved['client_code']} وحفظه محلياً ✅'),
          action: SnackBarAction(
            label: 'طباعة إيصال 80mm',
            onPressed: () {
              Receipt80mmService.printPaymentReceipt(
                gymName: ref.read(gymNameProvider),
                memberName: nameCtrl.text,
                memberCode: saved['client_code'].toString(),
                planName: '${daysCtrl.text} Days Plan',
                totalPrice: double.tryParse(totalCtrl.text) ?? 0,
                paidNow: double.tryParse(paidCtrl.text) ?? 0,
                remaining: (saved['remaining'] as num).toDouble(),
                endDate: saved['end_date'].toString(),
                receiptRef: saved['membership_code'].toString(),
              );
            },
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final recent = (_metrics['recent_checkins'] as List).cast<Map<String, Object?>>();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // KPI Row
          Row(
            children: [
              _kpiCard(context, 'دخول اليوم', '${_metrics['today_checkins']}', LucideIcons.scanLine, t.ink),
              const SizedBox(width: 14),
              _kpiCard(context, 'الأعضاء النشطين', '${_metrics['active_members']}', LucideIcons.users, t.ink),
              const SizedBox(width: 14),
              _kpiCard(context, 'إيراد اليوم', '${(_metrics['today_revenue'] as double).toStringAsFixed(0)} ج.م', LucideIcons.trendingUp, t.success),
              const SizedBox(width: 14),
              _kpiCard(context, 'مصروفات اليوم', '${(_metrics['today_expenses'] as double).toStringAsFixed(0)} ج.م', LucideIcons.receipt, t.danger),
            ],
          ),
          const SizedBox(height: 20),

          // USB QR / Barcode + Manual Check-In Panel
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: t.sheet,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.rule),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(LucideIcons.scanLine, size: 20, color: t.ink),
                    const SizedBox(width: 10),
                    const Text('تسجيل الدخول الفوري (ماسح USB أو يدوي)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _openQuickRegisterDialog,
                      icon: const Icon(LucideIcons.userPlus, size: 16),
                      label: const Text('تسجيل عضو سريع'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _scanCtrl,
                        focusNode: _scanFocus,
                        autofocus: true,
                        onSubmitted: _handleScan,
                        decoration: const InputDecoration(
                          hintText: 'امسح باركود / QR العضو أو اكتب الكود أو الهاتف ثم اضغط Enter...',
                          prefixIcon: Icon(LucideIcons.qrCode, size: 18),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: () => _handleScan(_scanCtrl.text),
                      child: const Text('تسجيل دخول'),
                    ),
                  ],
                ),

                if (_lastOutcome != null) ...[
                  const SizedBox(height: 14),
                  _buildOutcomeBanner(context, _lastOutcome!),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Live Recent Check-Ins Feed
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: t.sheet,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.rule),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('أحدث عمليات الدخول اليوم', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                if (recent.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: Text('لا توجد عمليات دخول مسجلة بعد.', style: TextStyle(color: t.ink3))),
                  )
                else
                  DataTable(
                    columns: const [
                      DataColumn(label: Text('العضو')),
                      DataColumn(label: Text('الكود')),
                      DataColumn(label: Text('الوقت')),
                      DataColumn(label: Text('نهاية الاشتراك')),
                      DataColumn(label: Text('المتبقي')),
                    ],
                    rows: recent.map((r) {
                      final rem = (r['remaining_amount'] as num?)?.toDouble() ?? 0.0;
                      return DataRow(cells: [
                        DataCell(Text((r['full_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                        DataCell(Text((r['code'] ?? '—').toString(), style: const TextStyle(fontFamily: 'monospace'))),
                        DataCell(Text((r['check_in_time'] ?? '').toString().replaceFirst('T', ' ').substring(0, 16))),
                        DataCell(Text((r['adjusted_end_date'] ?? '—').toString())),
                        DataCell(Text(
                          rem > 0 ? '${rem.toStringAsFixed(0)} ج.م' : 'خالص',
                          style: TextStyle(color: rem > 0 ? t.caution : t.success, fontWeight: FontWeight.w700),
                        )),
                      ]);
                    }).toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(BuildContext context, String label, String value, IconData icon, Color valueColor) {
    final t = context.tokens;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: t.sheet,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: t.rule),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(label, style: TextStyle(fontSize: 12, color: t.ink3, fontWeight: FontWeight.w600)),
                const Spacer(),
                Icon(icon, size: 16, color: t.ink3),
              ],
            ),
            const SizedBox(height: 8),
            Text(value, style: DumbbellTheme.scoreStyle(context, fontSize: 30, color: valueColor)),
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
