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
    this.onPageSizeChanged,
  });

  final int page;
  final int pageSize;
  final int itemCount;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int>? onPageSizeChanged;

  static const List<int> options = [10, 25, 50, 100];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasPrev = page > 1;
    final hasNext = itemCount >= pageSize;
    final currentOpt = options.contains(pageSize) ? pageSize : 10;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                'صفحة $page • عرض $itemCount سجل',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink3),
              ),
              if (onPageSizeChanged != null) ...[
                const SizedBox(width: 12),
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: t.sheet,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.rule),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: currentOpt,
                      isDense: true,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.ink),
                      items: options
                          .map((v) => DropdownMenuItem<int>(value: v, child: Text('$v / صفحة')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) onPageSizeChanged!(v);
                      },
                    ),
                  ),
                ),
              ],
            ],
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
