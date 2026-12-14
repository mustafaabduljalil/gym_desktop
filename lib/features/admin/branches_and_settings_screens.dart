import 'dart:async';
import 'dart:convert';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Branches Management Screen (matching /dashboard/branches)
class BranchesScreen extends ConsumerStatefulWidget {
  const BranchesScreen({super.key});

  @override
  ConsumerState<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends ConsumerState<BranchesScreen> {
  List<Map<String, Object?>> _branches = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('branches')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listAllBranches();
    if (mounted) setState(() => _branches = rows);
  }

  Future<void> _openDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final codeCtrl = TextEditingController(text: (existing?['code'] ?? '').toString());
    final addrCtrl = TextEditingController(text: (existing?['address'] ?? '').toString());
    final phoneCtrl = TextEditingController(text: (existing?['phone'] ?? '').toString());
    final capCtrl = TextEditingController(text: (existing?['capacity'] ?? 140).toString());
    final limitCtrl = TextEditingController(text: (existing?['daily_checkin_limit'] ?? 1).toString());
    var isActive = existing == null || (existing['is_active'] as num?)?.toInt() != 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة فرع جديد' : 'تعديل الفرع', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم الفرع *')),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'كود الفرع'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: capCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعة الاستيعابية'))),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: limitCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'الحد الأقصى للحضور اليومي للعميل (افتراضي: 1)'),
                ),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, decoration: const InputDecoration(labelText: 'الهاتف')),
                const SizedBox(height: 10),
                TextField(controller: addrCtrl, decoration: const InputDecoration(labelText: 'العنوان')),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  value: isActive,
                  onChanged: (v) => setLocal(() => isActive = v),
                  title: const Text('الفرع نشط'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await ref.read(gymRepositoryProvider).saveBranch(
                      uuid: existing?['sync_uuid']?.toString(),
                      name: nameCtrl.text,
                      code: codeCtrl.text,
                      address: addrCtrl.text,
                      phone: phoneCtrl.text,
                      capacity: int.tryParse(capCtrl.text) ?? 140,
                      dailyCheckinLimit: (int.tryParse(limitCtrl.text) ?? 1).clamp(1, 100),
                      isActive: isActive,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('إدارة الفروع', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: () => _openDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة فرع')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _branches.isEmpty
                  ? Center(child: Text('لا توجد فروع.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الاسم')),
                          DataColumn(label: Text('الكود')),
                          DataColumn(label: Text('الهاتف')),
                          DataColumn(label: Text('السعة')),
                          DataColumn(label: Text('الحالة')),
                          DataColumn(label: Text('تعديل')),
                        ],
                        rows: _branches.map((b) {
                          final active = (b['is_active'] as num?)?.toInt() != 0;
                          return DataRow(cells: [
                            DataCell(Text((b['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                            DataCell(Text((b['code'] ?? '—').toString(), style: const TextStyle(fontFamily: 'monospace'))),
                            DataCell(Text((b['phone'] ?? '—').toString())),
                            DataCell(Text('${b['capacity'] ?? 140}')),
                            DataCell(Text(active ? 'نشط' : 'معطل', style: TextStyle(color: active ? t.success : t.danger, fontWeight: FontWeight.w700))),
                            DataCell(IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openDialog(b))),
                          ]);
                        }).toList(),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Gym Settings Screen (matching Web /dashboard/settings — visual inputs, zero raw JSON)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _WorkingHourRow {
  _WorkingHourRow(String day, String hours)
      : dayCtrl = TextEditingController(text: day),
        hoursCtrl = TextEditingController(text: hours);
  final TextEditingController dayCtrl;
  final TextEditingController hoursCtrl;
  void dispose() {
    dayCtrl.dispose();
    hoursCtrl.dispose();
  }
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _brandPresets = [
    ('#FFD400', 'أصفر Dumbbell'),
    ('#3B82F6', 'أزرق'),
    ('#10B981', 'أخضر'),
    ('#F43F5E', 'أحمر'),
    ('#8B5CF6', 'بنفسجي'),
    ('#F97316', 'برتقالي'),
  ];

  final _brandCtrl = TextEditingController(text: '#FFD400');
  final _phoneCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _dailyLimitCtrl = TextEditingController(text: '1');
  final List<_WorkingHourRow> _hoursRows = [];

  String? _activeBranchUuid;
  String? _activeBranchName;
  String _floorStyle = 'dial';
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _brandCtrl.dispose();
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _dailyLimitCtrl.dispose();
    for (final r in _hoursRows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(gymRepositoryProvider);
    final s = await repo.getSettings();
    final activeBranch = await repo.getActiveBranch();
    if (!mounted) return;
    if (activeBranch != null) {
      _activeBranchUuid = activeBranch['sync_uuid']?.toString();
      _activeBranchName = activeBranch['name']?.toString();
      _dailyLimitCtrl.text = ((activeBranch['daily_checkin_limit'] as num?)?.toInt() ?? 1).clamp(1, 100).toString();
    }
    if (s != null) {
      _brandCtrl.text = (s['brand_color'] ?? '#FFD400').toString();
      _floorStyle = (s['floor_display_style'] ?? 'dial').toString();

      final rawContact = (s['contact_info'] ?? '').toString().trim();
      if (rawContact.isNotEmpty) {
        try {
          final map = jsonDecode(rawContact);
          if (map is Map) {
            _phoneCtrl.text = (map['phone'] ?? '').toString();
            _whatsappCtrl.text = (map['whatsapp'] ?? '').toString();
            _emailCtrl.text = (map['email'] ?? '').toString();
            _addressCtrl.text = (map['address'] ?? '').toString();
          }
        } catch (_) {
          _phoneCtrl.text = rawContact;
        }
      }

      final rawHours = (s['working_hours'] ?? '').toString().trim();
      if (rawHours.isNotEmpty) {
        try {
          final list = jsonDecode(rawHours);
          if (list is List) {
            for (final item in list) {
              if (item is Map) {
                _hoursRows.add(_WorkingHourRow(
                  (item['day'] ?? '').toString(),
                  (item['hours'] ?? '').toString(),
                ));
              }
            }
          }
        } catch (_) {}
      }
    }
    if (_hoursRows.isEmpty) {
      _hoursRows.add(_WorkingHourRow('السبت - الخميس', '06:00 AM - 11:00 PM'));
    }
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final contactJson = jsonEncode({
      'phone': _phoneCtrl.text.trim(),
      'whatsapp': _whatsappCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      'address': _addressCtrl.text.trim(),
    });
    final hoursJson = jsonEncode(
      _hoursRows
          .where((r) => r.dayCtrl.text.trim().isNotEmpty || r.hoursCtrl.text.trim().isNotEmpty)
          .map((r) => {'day': r.dayCtrl.text.trim(), 'hours': r.hoursCtrl.text.trim()})
          .toList(),
    );

    final brand = _brandCtrl.text.trim().isEmpty ? '#FFD400' : _brandCtrl.text.trim();
    await ref.read(gymRepositoryProvider).saveSettings(
          brandColor: brand,
          floorDisplayStyle: _floorStyle,
          contactInfo: contactJson,
          workingHours: hoursJson,
        );
    if (_activeBranchUuid != null && _activeBranchUuid!.isNotEmpty) {
      final limit = (int.tryParse(_dailyLimitCtrl.text) ?? 1).clamp(1, 100);
      await ref.read(gymRepositoryProvider).updateBranchDailyCheckinLimit(_activeBranchUuid!, limit);
    }
    ref.read(brandHexProvider.notifier).state = brand;
    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الإعدادات ومزامنتها بنجاح ✅')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (_loading) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Appearance Panel
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(22), border: Border.all(color: t.rule)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('المظهر والهوية', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                Text('لون الهوية الأساسي', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink2)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ..._brandPresets.map((preset) {
                      final (hex, label) = preset;
                      final c = DumbbellTheme.parseBrandHex(hex);
                      final selected = _brandCtrl.text.trim().toUpperCase() == hex;
                      return ChoiceChip(
                        selected: selected,
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 14, height: 14, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                        selectedColor: c.withValues(alpha: 0.22),
                        onSelected: (_) => setState(() => _brandCtrl.text = hex),
                      );
                    }),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _brandCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Hex مخصص'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('نمط عرض الإشغال في الداشبورد', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink2)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final opt in const [
                      ('dial', 'عداد دائري (Dial)', LucideIcons.gauge),
                      ('fuel', 'مقياس الطاقة (Fuel)', LucideIcons.flame),
                      ('bar', 'شريط تقدم (Bar)', LucideIcons.barChart2),
                    ])
                      ChoiceChip(
                        selected: _floorStyle == opt.$1,
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(opt.$3, size: 15, color: _floorStyle == opt.$1 ? t.accentInk : t.ink2),
                            const SizedBox(width: 6),
                            Text(opt.$2, style: TextStyle(fontWeight: FontWeight.w700, color: _floorStyle == opt.$1 ? t.accentInk : t.ink)),
                          ],
                        ),
                        selectedColor: t.accent,
                        onSelected: (_) => setState(() => _floorStyle = opt.$1),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Contact Info Panel
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(22), border: Border.all(color: t.rule)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('بيانات التواصل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'رقم الهاتف', prefixIcon: Icon(LucideIcons.phone, size: 16)))),
                    const SizedBox(width: 12),
                    Expanded(child: TextField(controller: _whatsappCtrl, decoration: const InputDecoration(labelText: 'واتساب', prefixIcon: Icon(LucideIcons.messageCircle, size: 16)))),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _emailCtrl, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(LucideIcons.mail, size: 16)))),
                    const SizedBox(width: 12),
                    Expanded(child: TextField(controller: _addressCtrl, decoration: const InputDecoration(labelText: 'العنوان', prefixIcon: Icon(LucideIcons.mapPin, size: 16)))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 3. Working Hours Panel
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(22), border: Border.all(color: t.rule)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('ساعات العمل', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _hoursRows.add(_WorkingHourRow('', ''))),
                      icon: const Icon(LucideIcons.plus, size: 15),
                      label: const Text('إضافة فترة'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...List.generate(_hoursRows.length, (i) {
                  final r = _hoursRows[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(child: TextField(controller: r.dayCtrl, decoration: const InputDecoration(labelText: 'الأيام (مثال: السبت - الخميس)'))),
                        const SizedBox(width: 10),
                        Expanded(child: TextField(controller: r.hoursCtrl, decoration: const InputDecoration(labelText: 'المواعيد (مثال: 6:00 AM - 11:00 PM)'))),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: Icon(LucideIcons.trash2, size: 16, color: t.danger),
                          onPressed: _hoursRows.length > 1
                              ? () => setState(() {
                                    r.dispose();
                                    _hoursRows.removeAt(i);
                                  })
                              : null,
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 14),
                if (_activeBranchUuid != null) ...[
                  TextField(
                    controller: _dailyLimitCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'الحد الأقصى للحضور اليومي للعميل (${_activeBranchName ?? 'الفرع'})',
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(LucideIcons.save, size: 16),
                    label: Text(_saving ? 'جاري الحفظ...' : 'حفظ جميع الإعدادات'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
