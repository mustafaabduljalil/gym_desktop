import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';

enum TableActionTone { primary, neutral, success, caution, danger }

/// Exact Dumbbell Web Design System compact pill button for table rows and cards.
class TableActionButton extends StatelessWidget {
  const TableActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = TableActionTone.neutral,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final TableActionTone tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (Color bg, Color fg, Color border) = switch (tone) {
      TableActionTone.primary => (t.accent, t.accentInk, t.accent),
      TableActionTone.neutral => (t.paper, t.ink, t.rule),
      TableActionTone.success => (t.success.withValues(alpha: 0.12), t.success, t.success.withValues(alpha: 0.35)),
      TableActionTone.caution => (t.caution.withValues(alpha: 0.14), t.caution, t.caution.withValues(alpha: 0.40)),
      TableActionTone.danger => (t.danger.withValues(alpha: 0.10), t.danger, t.danger.withValues(alpha: 0.35)),
    };

    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: fg),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
