import 'dart:math' as math;
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Exact Dumbbell Web Design System Panel (`rounded-[24px]`, `bg-sheet`, subtle hairline).
class DumbbellPanel extends StatelessWidget {
  const DumbbellPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.sheet,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: t.rule),
      ),
      child: child,
    );
  }
}

/// Exact Dumbbell Web Design System Status Badge Pill (`rounded-full`, tinted fill + dot).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final key = status.trim().toLowerCase();

    final (String label, Color color) = switch (key) {
      'active' || 'نشط' || 'نشطة' => ('نشط', t.success),
      'approved' || 'معتمد' => ('معتمد', t.success),
      'present' || 'حاضر' => ('حاضر', t.success),
      'converted' => ('تم التحويل', t.success),
      'pending' || 'قيد المراجعة' => ('قيد المراجعة', t.caution),
      'new' => ('جديد', const Color(0xFF3B82F6)),
      'contacted' => ('تم التواصل', const Color(0xFF8B5CF6)),
      'interested' => ('مهتم', t.caution),
      'available' || 'متاحة' => ('متاحة', t.success),
      'used' || 'مستخدمة' => ('مستخدمة', t.ink3),
      'transferred' => ('محوّل', const Color(0xFF0EA5E9)),
      'expired' || 'منتهي' => ('منتهي', t.danger),
      'cancelled' || 'ملغي' => ('ملغي', t.danger),
      'rejected' || 'مرفوض' => ('مرفوض', t.danger),
      'lost' => ('غير مهتم', t.ink3),
      'inactive' || 'معطل' || 'معطلة' => ('معطل', t.danger),
      _ => (status.isEmpty || status == '—' ? '—' : status, t.ink3),
    };

    if (label == '—') {
      return Text('—', style: TextStyle(color: t.ink3));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color, height: 1.1)),
        ],
      ),
    );
  }
}

/// Exact Dumbbell Web Design System Payment Method Badge Pill.
class PaymentMethodBadge extends StatelessWidget {
  const PaymentMethodBadge({super.key, required this.method});

  final int method;

  @override
  Widget build(BuildContext context) {
    final (String label, IconData icon, Color color) = switch (method) {
      2 => ('إنستاباي', LucideIcons.zap, const Color(0xFF8B5CF6)),
      3 => ('محفظة', LucideIcons.smartphone, const Color(0xFFF59E0B)),
      4 => ('تحويل بنكي', LucideIcons.building2, const Color(0xFF0EA5E9)),
      _ => ('كاش', LucideIcons.banknote, const Color(0xFF10B981)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color, height: 1.1)),
        ],
      ),
    );
  }
}

/// Exact Dumbbell Web Floor Display Visual supporting `dial`, `fuel`, and `bar` styles.
class FloorOccupancyVisual extends StatelessWidget {
  const FloorOccupancyVisual({
    super.key,
    required this.style,
    required this.current,
    required this.capacity,
  });

  final String style;
  final int current;
  final int capacity;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final pct = capacity > 0 ? (current / capacity).clamp(0.0, 1.0) : 0.0;
    final pctInt = (pct * 100).round();
    final activeColor = pct > 0.85 ? t.danger : (pct > 0.65 ? t.caution : t.accent);

    if (style == 'bar') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('$current / $capacity', style: DumbbellTheme.scoreStyle(context, fontSize: 24)),
              const Spacer(),
              Text('$pctInt%', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: activeColor)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(value: pct, minHeight: 12, backgroundColor: t.paper, color: activeColor),
          ),
        ],
      );
    }

    if (style == 'fuel') {
      const segments = 12;
      final filled = (pct * segments).round().clamp(0, segments);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('$current / $capacity', style: DumbbellTheme.scoreStyle(context, fontSize: 24)),
              const Spacer(),
              Text('$pctInt%', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: activeColor)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(segments, (i) {
              final on = i < filled;
              return Expanded(
                child: Container(
                  height: 22,
                  margin: EdgeInsets.only(left: i == segments - 1 ? 0 : 4),
                  decoration: BoxDecoration(
                    color: on ? activeColor : t.paper,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: on ? activeColor : t.rule),
                  ),
                ),
              );
            }),
          ),
        ],
      );
    }

    // Default: 'dial' (Circular Arc Gauge)
    return Center(
      child: SizedBox(
        width: 150,
        height: 106,
        child: CustomPaint(
          painter: _FloorDialPainter(progress: pct, trackColor: t.paper, activeColor: activeColor),
          child: Align(
            alignment: const Alignment(0, 0.55),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$pctInt%', style: DumbbellTheme.scoreStyle(context, fontSize: 30, color: t.ink)),
                Text('$current / $capacity', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: t.ink3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FloorDialPainter extends CustomPainter {
  _FloorDialPainter({required this.progress, required this.trackColor, required this.activeColor});
  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.82);
    final radius = math.min(size.width / 2 - 12, size.height * 0.72);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);
    if (progress > 0) {
      canvas.drawArc(rect, math.pi, math.pi * progress.clamp(0.0, 1.0), false, activePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _FloorDialPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.activeColor != activeColor;
}

/// 7-Day Revenue Bar Chart matching Web Dashboard Revenue panel.
class Revenue7DaysChart extends StatelessWidget {
  const Revenue7DaysChart({super.key, required this.days});

  final List<Map<String, dynamic>> days;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (days.isEmpty) {
      return Center(child: Text('لا توجد بيانات إيراد.', style: TextStyle(color: t.ink3, fontSize: 12)));
    }
    final maxVal = days.fold<double>(1, (m, d) => math.max(m, (d['total'] as num?)?.toDouble() ?? 0));

    return SizedBox(
      height: 118,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: days.map((d) {
          final val = (d['total'] as num?)?.toDouble() ?? 0;
          final ratio = (val / maxVal).clamp(0.05, 1.0);
          final label = (d['label'] ?? '').toString();
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    val > 0 ? val.toStringAsFixed(0) : '0',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: t.ink3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: ratio,
                        child: Container(
                          width: 24,
                          decoration: BoxDecoration(
                            color: val > 0 ? t.accent : t.paper,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: t.ink2)),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
