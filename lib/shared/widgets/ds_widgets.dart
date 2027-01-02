import 'dart:math' as math;
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Safely formats an ISO date or datetime string up to 16 chars (`YYYY-MM-DD HH:mm`) without throwing RangeError.
String fmtShortDateTime(Object? raw) {
  final s = (raw ?? '').toString().replaceFirst('T', ' ').trim();
  if (s.isEmpty) return '—';
  return s.length > 16 ? s.substring(0, 16) : s;
}

/// Exact Dumbbell Web Design System Panel (`rounded-[24px]`, `bg-sheet`, subtle hairline).
class DumbbellPanel extends StatelessWidget {
  const DumbbellPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(24),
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
        borderRadius: BorderRadius.circular(28),
      ),
      child: child,
    );
  }
}

/// Web-parity full-width table container (`bg-sheet`, `rounded-[28px]`, horizontal scroll only when narrow).
class DumbbellTableShell extends StatelessWidget {
  const DumbbellTableShell({
    super.key,
    required this.child,
    this.header,
    this.isEmpty = false,
    this.emptyText = 'لا توجد بيانات.',
  });

  final Widget child;
  final Widget? header;
  final bool isEmpty;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 12),
      decoration: BoxDecoration(
        color: t.sheet,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null) ...[
            header!,
            const SizedBox(height: 16),
          ],
          Expanded(
            child: isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(emptyText, style: TextStyle(color: t.ink3, fontWeight: FontWeight.w600)),
                    ),
                  )
                : RepaintBoundary(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: constraints.maxWidth),
                              child: child,
                            ),
                          ),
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
      'ending' || 'ending soon' || 'ينتهي قريباً' => ('ينتهي قريباً', t.caution),
      'frozen' || 'مجمد' => ('مجمد', t.caution),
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

    // Default: 'dial' (Web Speedometer Arc Gauge)
    return Center(
      child: SizedBox(
        width: 220,
        height: 150,
        child: CustomPaint(
          painter: _FloorDialPainter(
            progress: pct,
            trackColor: t.stage,
            activeColor: activeColor,
            dangerColor: t.danger.withValues(alpha: 0.25),
            tickColor: t.ink3.withValues(alpha: 0.45),
            needleColor: t.ink,
          ),
          child: Align(
            alignment: const Alignment(0, 0.45),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$current', style: DumbbellTheme.scoreStyle(context, fontSize: 38, color: t.ink)),
                Text('داخل الصالة الآن', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: t.ink3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FloorDialPainter extends CustomPainter {
  _FloorDialPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
    required this.dangerColor,
    required this.tickColor,
    required this.needleColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;
  final Color dangerColor;
  final Color tickColor;
  final Color needleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.78);
    final radius = math.min(size.width / 2 - 18, size.height * 0.68);
    final rect = Rect.fromCircle(center: center, radius: radius);

    const startAngle = math.pi * 0.85;
    const sweepTotal = math.pi * 1.3;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.butt;

    final dangerPaint = Paint()
      ..color = dangerColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.butt;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, startAngle, sweepTotal * 0.8, false, trackPaint);
    canvas.drawArc(rect, startAngle + sweepTotal * 0.8, sweepTotal * 0.2, false, dangerPaint);
    if (progress > 0) {
      canvas.drawArc(rect, startAngle, sweepTotal * progress.clamp(0.0, 1.0), false, activePaint);
    }

    // Inner tick marks
    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    const ticks = 20;
    for (var i = 0; i <= ticks; i++) {
      final frac = i / ticks;
      final a = startAngle + sweepTotal * frac;
      final isMajor = i % 5 == 0;
      final rOuter = radius - 14;
      final rInner = rOuter - (isMajor ? 8 : 4);
      canvas.drawLine(
        Offset(center.dx + math.cos(a) * rInner, center.dy + math.sin(a) * rInner),
        Offset(center.dx + math.cos(a) * rOuter, center.dy + math.sin(a) * rOuter),
        tickPaint,
      );
    }

    // Speedometer needle at progress angle
    final needleAngle = startAngle + sweepTotal * progress.clamp(0.0, 1.0);
    final needlePaint = Paint()
      ..color = needleColor
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final nStart = radius - 22;
    final nEnd = radius + 6;
    canvas.drawLine(
      Offset(center.dx + math.cos(needleAngle) * nStart, center.dy + math.sin(needleAngle) * nStart),
      Offset(center.dx + math.cos(needleAngle) * nEnd, center.dy + math.sin(needleAngle) * nEnd),
      needlePaint,
    );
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
