import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dumbbell_desktop/app/config/app_config.dart';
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
  bool _hoveringRail = false;
  String? _openSectionId;
  List<String> _favKeys = [];
  String? _branchName;
  String? _loadedBranchUuid;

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
    final branchUuid = ref.read(deviceBranchUuidProvider) ?? ref.read(currentUserProvider)?['branch_uuid']?.toString();
    String? branchName;
    if (branchUuid != null && branchUuid.isNotEmpty) {
      final rows = await db.db.query('branches', columns: ['name'], where: 'sync_uuid = ?', whereArgs: [branchUuid], limit: 1);
      if (rows.isNotEmpty) {
        branchName = rows.first['name']?.toString();
      }
    }
    if (!mounted) return;
    if (modeStr == 'expanded' || modeStr == 'hover' || modeStr == 'collapsed') {
      ref.read(sidebarModeProvider.notifier).state = modeStr!;
    }
    setState(() {
      _loadedBranchUuid = branchUuid;
      _branchName = branchName;
      if (favJson != null && favJson.isNotEmpty) {
        try {
          _favKeys = (jsonDecode(favJson) as List).map((e) => e.toString()).toList();
        } catch (_) {}
      }
    });
  }

  Future<void> _loadBranchName(String branchUuid) async {
    if (branchUuid == _loadedBranchUuid) return;
    _loadedBranchUuid = branchUuid;
    final rows = await ref.read(localDatabaseProvider).db.query(
          'branches',
          columns: ['name'],
          where: 'sync_uuid = ?',
          whereArgs: [branchUuid],
          limit: 1,
        );
    if (!mounted) return;
    setState(() {
      _branchName = rows.isNotEmpty ? rows.first['name']?.toString() : null;
    });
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

  SidebarMode _currentMode() {
    final m = ref.watch(sidebarModeProvider);
    return switch (m) {
      'expanded' => SidebarMode.expanded,
      'hover' => SidebarMode.hover,
      _ => SidebarMode.collapsed,
    };
  }

  bool get _isWide {
    final m = _currentMode();
    return m == SidebarMode.expanded || (m == SidebarMode.hover && _hoveringRail);
  }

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

  Widget _buildBrandLogo(String gymName, String? logoPath, String? logoUrl, DumbbellTokens t) {
    Widget fallbackAsset() => Image.asset(
          'assets/images/logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Center(
            child: Text(
              gymName.trim().isNotEmpty ? gymName.trim().substring(0, 1).toUpperCase() : 'D',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: t.accentInk),
            ),
          ),
        );

    if (logoPath != null && logoPath.isNotEmpty && File(logoPath).existsSync()) {
      return Image.file(
        File(logoPath),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallbackAsset(),
      );
    }
    if (logoUrl != null && logoUrl.isNotEmpty) {
      final raw = logoUrl.trim();
      final resolvedUrl = (raw.startsWith('http://') || raw.startsWith('https://'))
          ? raw
          : '${AppConfig.defaultCloudUrl}${raw.startsWith('/') ? '' : '/'}$raw';
      return Image.network(
        resolvedUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallbackAsset(),
      );
    }
    return fallbackAsset();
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
    final gymLogoPath = ref.watch(gymLogoPathProvider);
    final gymLogoUrl = ref.watch(gymLogoUrlProvider);
    final mode = ref.watch(desktopModeProvider);
    final currentUser = ref.watch(currentUserProvider);
    final activeBranchUuid = ref.watch(deviceBranchUuidProvider) ?? currentUser?['branch_uuid']?.toString();
    if (activeBranchUuid != null && activeBranchUuid.isNotEmpty && activeBranchUuid != _loadedBranchUuid) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadBranchName(activeBranchUuid));
    }
    final sidebarMode = _currentMode();
    final wide = _isWide;
    final hasSettings = widget.sections.any((s) => s.id == 'settings');
    final sections = _buildRenderSections().where((s) => wide || s.id != 'settings').toList();
    final managerName = (currentUser?['name'] ?? 'Admin').toString().split(' ').first;

    return MouseRegion(
      onEnter: (_) {
        if (sidebarMode == SidebarMode.hover) setState(() => _hoveringRail = true);
      },
      onExit: (_) {
        if (sidebarMode == SidebarMode.hover) setState(() => _hoveringRail = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
        width: wide ? 284 : 96,
        color: t.paper,
        child: Column(
          children: [
            // Web-parity Header: Circular 56x56 Accent Mark + Gym Name
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 20 : 14, 20, wide ? 20 : 14, 16),
              child: Row(
                mainAxisAlignment: wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: t.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: t.rule.withValues(alpha: 0.4)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _buildBrandLogo(gymName, gymLogoPath, gymLogoUrl, t),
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
                            (_branchName != null && _branchName!.isNotEmpty)
                                ? 'فرع · $_branchName'
                                : (mode == 'sync' ? 'متصل بالسحابة' : 'نسخة مستقلة'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: t.ink3, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Navigation List (1:1 Web Sidebar.tsx `RailRow` + `SubList`)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 12),
                itemCount: sections.length,
                itemBuilder: (context, idx) {
                  final sec = sections[idx];
                  final hasSub = sec.subItems.isNotEmpty;
                  final isOpen = _openSectionId == sec.id;
                  final sectionActive = widget.activeKey == sec.id ||
                      sec.subItems.any((sub) => sub.key == widget.activeKey);

                  return _RailRow(
                    sec: sec,
                    wide: wide,
                    active: sectionActive,
                    expanded: isOpen,
                    activeKey: widget.activeKey,
                    favKeys: _favKeys,
                    onHoverEnter: (itemCtx) {
                      if (!wide && hasSub) _showFlyout(itemCtx, sec);
                    },
                    onHoverExit: () {
                      if (!wide && hasSub) _scheduleFlyoutClose();
                    },
                    onPress: (itemCtx) {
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
                    onSelectSub: (key) => widget.onSelectKey(key),
                    onToggleFav: _toggleFav,
                  );
                },
              ),
            ),

            // Web-parity Footer: Circular Settings & Log out pills (narrow) or Log out · {managerName} (wide)
            Padding(
              padding: EdgeInsets.fromLTRB(wide ? 16 : 22, 6, wide ? 16 : 22, 16),
              child: Column(
                children: [
                  if (wide) Divider(height: 12, color: t.rule),
                  if (!wide && hasSettings)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Tooltip(
                        message: 'الإعدادات',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => widget.onSelectKey('settings'),
                          child: Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: widget.activeKey == 'settings' ? t.accent : t.sheet,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.settings,
                              size: 20,
                              color: widget.activeKey == 'settings' ? t.accentInk : t.ink2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (currentUser != null)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () async {
                        await ref.read(gymRepositoryProvider).logoutStaff();
                        ref.read(currentUserProvider.notifier).state = null;
                      },
                      child: wide
                          ? Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(LucideIcons.logOut, size: 18, color: t.ink2),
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
                              ),
                            )
                          : Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(color: t.sheet, shape: BoxShape.circle),
                              child: Icon(LucideIcons.logOut, size: 20, color: t.ink2),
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

class _RailRow extends StatefulWidget {
  const _RailRow({
    required this.sec,
    required this.wide,
    required this.active,
    required this.expanded,
    required this.activeKey,
    required this.favKeys,
    required this.onHoverEnter,
    required this.onHoverExit,
    required this.onPress,
    required this.onSelectSub,
    required this.onToggleFav,
  });

  final SidebarSection sec;
  final bool wide;
  final bool active;
  final bool expanded;
  final String activeKey;
  final List<String> favKeys;
  final ValueChanged<BuildContext> onHoverEnter;
  final VoidCallback onHoverExit;
  final ValueChanged<BuildContext> onPress;
  final ValueChanged<String> onSelectSub;
  final ValueChanged<String> onToggleFav;

  @override
  State<_RailRow> createState() => _RailRowState();
}

class _RailRowState extends State<_RailRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasSub = widget.sec.subItems.isNotEmpty;
    final hot = widget.active || _hovered || (widget.expanded && !widget.wide);
    final pillBg = hot
        ? t.accent
        : widget.wide
            ? Colors.transparent
            : t.sheet;
    final fg = hot ? t.accentInk : t.ink2;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Builder(
            builder: (itemCtx) => MouseRegion(
              onEnter: (_) {
                setState(() => _hovered = true);
                widget.onHoverEnter(itemCtx);
              },
              onExit: (_) {
                setState(() => _hovered = false);
                widget.onHoverExit();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (widget.active && !widget.wide)
                      Positioned(
                        top: -5,
                        bottom: -5,
                        right: Directionality.of(context) == TextDirection.rtl ? 0 : -22,
                        left: Directionality.of(context) == TextDirection.rtl ? -22 : 0,
                        child: Container(
                          decoration: BoxDecoration(
                            color: t.stage,
                            borderRadius: BorderRadius.horizontal(
                              right: Directionality.of(context) == TextDirection.rtl ? const Radius.circular(999) : Radius.zero,
                              left: Directionality.of(context) == TextDirection.rtl ? Radius.zero : const Radius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => widget.onPress(itemCtx),
                      child: Container(
                        height: 52,
                        width: widget.wide ? double.infinity : 52,
                        padding: widget.wide ? const EdgeInsets.only(left: 16) : EdgeInsets.zero,
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisAlignment: widget.wide ? MainAxisAlignment.start : MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 52,
                              height: 52,
                              child: Icon(widget.sec.icon, size: 22, color: fg),
                            ),
                            if (widget.wide) ...[
                              Expanded(
                                child: Text(
                                  widget.sec.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: fg,
                                    fontWeight: widget.active ? FontWeight.w800 : FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              if (!hasSub && widget.sec.id != 'dashboard')
                                _StarPinButton(
                                  starred: widget.favKeys.contains(widget.sec.id),
                                  onTap: () => widget.onToggleFav(widget.sec.id),
                                  color: fg,
                                ),
                              if (hasSub)
                                AnimatedRotation(
                                  turns: widget.expanded ? 0.5 : 0.0,
                                  duration: const Duration(milliseconds: 200),
                                  child: Icon(LucideIcons.chevronDown, size: 16, color: fg),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.wide && hasSub && widget.expanded)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Container(
                margin: const EdgeInsetsDirectional.only(start: 24),
                padding: const EdgeInsetsDirectional.only(start: 12),
                decoration: BoxDecoration(
                  border: BorderDirectional(start: BorderSide(color: t.rule, width: 2)),
                ),
                child: Column(
                  children: widget.sec.subItems.map((sub) {
                    return _SubItemTile(
                      sub: sub,
                      active: widget.activeKey == sub.key,
                      starred: widget.favKeys.contains(sub.key),
                      showStar: widget.sec.id != 'favorites',
                      onTap: () => widget.onSelectSub(sub.key),
                      onToggleFav: () => widget.onToggleFav(sub.key),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SubItemTile extends StatefulWidget {
  const _SubItemTile({
    required this.sub,
    required this.active,
    required this.starred,
    required this.showStar,
    required this.onTap,
    required this.onToggleFav,
  });

  final SidebarSubItem sub;
  final bool active;
  final bool starred;
  final bool showStar;
  final VoidCallback onTap;
  final VoidCallback onToggleFav;

  @override
  State<_SubItemTile> createState() => _SubItemTileState();
}

class _SubItemTileState extends State<_SubItemTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bg = widget.active
        ? t.accent
        : _hovered
            ? t.sheet
            : Colors.transparent;
    final fg = widget.active
        ? t.accentInk
        : _hovered
            ? t.ink
            : t.ink2;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.sub.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14.5,
                      fontWeight: widget.active ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                ),
                if (widget.showStar)
                  _StarPinButton(
                    starred: widget.starred,
                    onTap: widget.onToggleFav,
                    color: fg,
                  ),
              ],
            ),
          ),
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
