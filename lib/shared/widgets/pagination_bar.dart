import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class PaginationBar extends StatelessWidget {
  const PaginationBar({
    super.key,
    required this.page,
    required this.pageSize,
    required this.itemCount,
    required this.onPageChanged,
  });

  final int page;
  final int pageSize;
  final int itemCount;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasPrev = page > 1;
    final hasNext = itemCount >= pageSize;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'صفحة $page • عرض $itemCount سجل',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink3),
          ),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: hasPrev ? () => onPageChanged(page - 1) : null,
                icon: const Icon(LucideIcons.chevronRight, size: 15),
                label: const Text('السابق'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: hasNext ? () => onPageChanged(page + 1) : null,
                icon: const Icon(LucideIcons.chevronLeft, size: 15),
                label: const Text('التالي'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
