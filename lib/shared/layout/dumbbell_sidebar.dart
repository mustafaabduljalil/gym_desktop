import 'dart:async';
import 'dart:convert';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum SidebarMode { expanded, hover, collapsed }

class SidebarSubItem {
  const SidebarSubItem({
    required this.key,
    required this.label,
    required this.icon,
    required this.page,
  });

  final String key;
  final String label;
  final IconData icon;
  final Widget page;
}

class SidebarSection {
  const SidebarSection({
    required this.id,
    required this.group,
    required this.label,
    required this.icon,
    this.page,
    this.subItems = const [],
  });

  final String id;
  final String group;
  final String label;
  final IconData icon;
  final Widget? page;
  final List<SidebarSubItem> subItems;
}

/// Exact Dumbbell Web Design System Sidebar (`Sidebar.tsx`):
/// - Background: `t.paper` (`#F4F4F1` Light / `#080808` Dark) with `t.ink`
/// - Circular `56x56` `#FFD400` brand mark
/// - 3 modes: Expanded (276px), Expand-on-Hover (92px->276px), Icons-Only + `t.raise` Flyout
/// - Active section merges into `t.stage` with `#FFD400` icon pill; inline sub-items use `rounded-2xl`
/// - Dynamic Favourites (`Star`), clean bottom divider + `تسجيل الخروج · {managerName}`
class DumbbellSidebar extends ConsumerStatefulWidget {
  const DumbbellSidebar({
    super.key,
    required this.sections,
    required this.activeKey,
    required this.onSelectKey,
  });

  final List<SidebarSection> sections;
  final String activeKey;
  final ValueChanged<String> onSelectKey;

  @override
  ConsumerState<DumbbellSidebar> createState() => _DumbbellSidebarState();
}

class _DumbbellSidebarState extends ConsumerState<DumbbellSidebar> {
  SidebarMode _mode = SidebarMode.expanded;
  bool _hoveringRail = false;
  String? _openSectionId;
  List<String> _favKeys = [];

  OverlayEntry? _flyoutEntry;
  Timer? _flyoutCloseTimer;

  @override
  void initState() {
    super.initState();
    _openSectionId = _sectionIdForKey(widget.activeKey);
    _restorePrefs();
  }

  @override
  void didUpdateWidget(covariant DumbbellSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeKey != widget.activeKey) {
      final sec = _sectionIdForKey(widget.activeKey);
      if (sec != null) _openSectionId = sec;
    }
  }

  @override
  void dispose() {
    _flyoutCloseTimer?.cancel();
    _removeFlyout();
    super.dispose();
  }

  Future<void> _restorePrefs() async {
    final db = ref.read(localDatabaseProvider);
    final modeStr = await db.getState('sidebar_mode');
    final favJson = await db.getState('sidebar_favs');
    if (!mounted) return;
    setState(() {
      _mode = switch (modeStr) {
        'hover' => SidebarMode.hover,
        'collapsed' => SidebarMode.collapsed,
        _ => SidebarMode.expanded,
      };
      if (favJson != null && favJson.isNotEmpty) {
        try {
          _favKeys = (jsonDecode(favJson) as List).map((e) => e.toString()).toList();
        } catch (_) {}
      }
    });
  }

  Future<void> _cycleMode() async {
    final next = switch (_mode) {
      SidebarMode.expanded => SidebarMode.hover,
      SidebarMode.hover => SidebarMode.collapsed,
      SidebarMode.collapsed => SidebarMode.expanded,
    };
    _removeFlyout();
    setState(() {
      _mode = next;
      _hoveringRail = false;
    });
    await ref.read(localDatabaseProvider).setState('sidebar_mode', next.name);
  }

  Future<void> _toggleFav(String key) async {
    setState(() {
      if (_favKeys.contains(key)) {
        _favKeys = _favKeys.where((k) => k != key).toList();
      } else {
        _favKeys = [..._favKeys, key];
      }
    });
    await ref.read(localDatabaseProvider).setState('sidebar_favs', jsonEncode(_favKeys));
  }

  String? _sectionIdForKey(String key) {
    for (final s in widget.sections) {
      if (s.id == key || s.subItems.any((sub) => sub.key == key)) {
        return s.id;
      }
    }
    return null;
  }

  bool get _isWide => _mode == SidebarMode.expanded || (_mode == SidebarMode.hover && _hoveringRail);

  void _removeFlyout() {
    _flyoutEntry?.remove();
    _flyoutEntry = null;
  }

  void _scheduleFlyoutClose() {
    _flyoutCloseTimer?.cancel();
    _flyoutCloseTimer = Timer(const Duration(milliseconds: 180), _removeFlyout);
  }

  void _showFlyout(BuildContext itemCtx, SidebarSection sec) {
    if (_isWide || sec.subItems.isEmpty) return;
    _flyoutCloseTimer?.cancel();
    _removeFlyout();

    final box = itemCtx.findRenderObject() as RenderBox?;
    if (box == null) return;
    final pos = box.localToGlobal(Offset.zero);
    final size = box.size;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final screenW = MediaQuery.of(context).size.width;

    _flyoutEntry = OverlayEntry(
      builder: (ctx) {
        final t = context.tokens;
        return Positioned(
          top: pos.dy.clamp(16.0, MediaQuery.of(context).size.height - 280),
          right: isRtl ? (screenW - pos.dx + 12) : null,
          left: isRtl ? null : (pos.dx + size.width + 12),
          child: MouseRegion(
            onEnter: (_) => _flyoutCloseTimer?.cancel(),
            onExit: (_) => _scheduleFlyoutClose(),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 260,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: t.raise,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 32, offset: Offset(0, 14))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Text(
                        sec.label,
                        style: TextStyle(color: t.ink, fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ),
                    ...sec.subItems.map((sub) {
                      final active = widget.activeKey == sub.key;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            _removeFlyout();
                            widget.onSelectKey(sub.key);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            decoration: BoxDecoration(
                              color: active ? t.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Icon(sub.icon, size: 16, color: active ? t.accentInk : t.ink2),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    sub.label,
                                    style: TextStyle(
                                      color: active ? t.accentInk : t.ink2,
                                      fontSize: 13.5,
                                      fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    Overlay.of(context).insert(_flyoutEntry!);
  }

  List<SidebarSection> _buildRenderSections() {
    final favEntries = <SidebarSubItem>[];
    for (final k in _favKeys) {
      for (final sec in widget.sections) {
        if (sec.id == k && sec.page != null) {
          favEntries.add(SidebarSubItem(key: sec.id, label: sec.label, icon: sec.icon, page: sec.page!));
        }
        for (final sub in sec.subItems) {
          if (sub.key == k) favEntries.add(sub);
        }
      }
    }
    if (favEntries.isEmpty || widget.sections.isEmpty) return widget.sections;
    final favSec = SidebarSection(
      id: 'favorites',
      group: 'الرئيسية',
      label: 'المفضلة',
      icon: LucideIcons.star,
      subItems: favEntries,
    );
    return [widget.sections.first, favSec, ...widget.sections.skip(1)];
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final gymName = ref.watch(gymNameProvider);
    final mode = ref.watch(desktopModeProvider);
    final currentUser = ref.watch(currentUserProvider);
    final wide = _isWide;
    final sections = _buildRenderSections();
    final managerName = (currentUser?['name'] ?? 'Admin').toString().split(' ').first;

    final (IconData modeIcon, String modeTip) = switch (_mode) {
      SidebarMode.expanded => (LucideIcons.menu, 'مفتوحة دائماً — اضغط للتبديل'),
      SidebarMode.hover => (LucideIcons.mousePointer2, 'تُفتح عند المرور — اضغط للتبديل'),
      SidebarMode.collapsed => (LucideIcons.ellipsisVertical, 'أيقونات فقط — اضغط للتبديل'),
    };

    return MouseRegion(
      onEnter: (_) {
        if (_mode == SidebarMode.hover) setState(() => _hoveringRail = true);
      },
      onExit: (_) {
        if (_mode == SidebarMode.hover) setState(() => _hoveringRail = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        width: wide ? 276 : 92,
        color: t.paper,
        child: Column(
          children: [
            // Web-parity Header: Circular 56x56 Accent Mark + Gym Name
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 18 : 14, 20, wide ? 14 : 14, 16),
              child: Row(
                mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: t.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: t.rule.withValues(alpha: 0.4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/images/logo.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Center(
                        child: Text(
                          gymName.trim().isNotEmpty ? gymName.trim().substring(0, 1).toUpperCase() : 'D',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: t.accentInk),
                        ),
                      ),
                    ),
                  ),
                  if (wide) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            gymName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.ink, fontWeight: FontWeight.w900, fontSize: 16),
                          ),
                          Text(
                            mode == 'sync' ? 'متصل بالسحابة' : 'نسخة مستقلة',
                            style: TextStyle(color: t.ink3, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    Tooltip(
                      message: modeTip,
                      child: IconButton(
                        onPressed: _cycleMode,
                        icon: Icon(modeIcon, size: 17, color: t.ink2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!wide)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Tooltip(
                  message: modeTip,
                  child: IconButton(
                    onPressed: _cycleMode,
                    icon: Icon(modeIcon, size: 17, color: t.ink2),
                  ),
                ),
              ),

            // Navigation List (matching Web Sidebar.tsx `bg-paper` + `bg-stage` active + `rounded-2xl` sub-items)
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.symmetric(horizontal: wide ? 12 : 12, vertical: 6),
                itemCount: sections.length,
                itemBuilder: (context, idx) {
                  final sec = sections[idx];
                  final showGroup = wide && (idx == 0 || sections[idx - 1].group != sec.group);
                  final hasSub = sec.subItems.isNotEmpty;
                  final isOpen = _openSectionId == sec.id;
                  final sectionActive = widget.activeKey == sec.id ||
                      sec.subItems.any((sub) => sub.key == widget.activeKey);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showGroup)
                        Padding(
                          padding: EdgeInsets.fromLTRB(16, idx == 0 ? 4 : 14, 16, 6),
                          child: Text(
                            sec.group,
                            style: TextStyle(
                              color: t.ink3,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      Builder(
                        builder: (itemCtx) => MouseRegion(
                          onEnter: (_) {
                            if (!wide && hasSub) _showFlyout(itemCtx, sec);
                          },
                          onExit: (_) {
                            if (!wide && hasSub) _scheduleFlyoutClose();
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                if (hasSub) {
                                  if (!wide) {
                                    _showFlyout(itemCtx, sec);
                                  } else {
                                    setState(() => _openSectionId = isOpen ? null : sec.id);
                                  }
                                } else {
                                  _removeFlyout();
                                  widget.onSelectKey(sec.id);
                                }
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                padding: EdgeInsets.symmetric(horizontal: wide ? 10 : 0, vertical: 6),
                                decoration: BoxDecoration(
                                  color: sectionActive ? t.stage : Colors.transparent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: sectionActive ? t.accent : Colors.transparent,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        sec.icon,
                                        size: 18,
                                        color: sectionActive ? t.accentInk : t.ink2,
                                      ),
                                    ),
                                    if (wide) ...[
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          sec.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: sectionActive ? t.ink : t.ink2,
                                            fontWeight: sectionActive ? FontWeight.w800 : FontWeight.w600,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                      if (!hasSub && sec.id != 'dashboard')
                                        _StarPinButton(
                                          starred: _favKeys.contains(sec.id),
                                          onTap: () => _toggleFav(sec.id),
                                          color: t.ink2,
                                        ),
                                      if (hasSub)
                                        AnimatedRotation(
                                          turns: isOpen ? 0.5 : 0.0,
                                          duration: const Duration(milliseconds: 180),
                                          child: Icon(LucideIcons.chevronDown, size: 15, color: t.ink3),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (wide && hasSub && isOpen)
                        Padding(
                          padding: const EdgeInsets.only(right: 22, left: 6, bottom: 6, top: 2),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(right: BorderSide(color: t.rule, width: 2)),
                            ),
                            padding: const EdgeInsets.only(right: 10),
                            child: Column(
                              children: sec.subItems.map((sub) {
                                final subActive = widget.activeKey == sub.key;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () => widget.onSelectKey(sub.key),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: subActive ? t.accent : Colors.transparent,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(sub.icon, size: 15, color: subActive ? t.accentInk : t.ink3),
                                          const SizedBox(width: 9),
                                          Expanded(
                                            child: Text(
                                              sub.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: subActive ? t.accentInk : t.ink2,
                                                fontSize: 13,
                                                fontWeight: subActive ? FontWeight.w800 : FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          if (sec.id != 'favorites')
                                            _StarPinButton(
                                              starred: _favKeys.contains(sub.key),
                                              onTap: () => _toggleFav(sub.key),
                                              color: subActive ? t.accentInk : t.ink3,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),

            // Web-parity Footer: Divider + Log out · {managerName}
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 16 : 12, 6, wide ? 16 : 12, 14),
              child: Column(
                children: [
                  Divider(height: 12, color: t.rule),
                  if (currentUser != null)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () async {
                        await ref.read(gymRepositoryProvider).logoutStaff();
                        ref.read(currentUserProvider.notifier).state = null;
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        child: Row(
                          mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.logOut, size: 18, color: t.ink2),
                            if (wide) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'تسجيل الخروج · $managerName',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: t.ink2, fontSize: 13, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StarPinButton extends StatelessWidget {
  const _StarPinButton({
    required this.starred,
    required this.onTap,
    required this.color,
  });

  final bool starred;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(
          LucideIcons.star,
          size: 13,
          color: starred ? t.accent : color.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}
