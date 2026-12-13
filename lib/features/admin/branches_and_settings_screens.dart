import 'dart:async';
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

/// Gym Settings Screen (matching /dashboard/settings)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _brandCtrl = TextEditingController(text: '#FFD400');
  final _contactCtrl = TextEditingController();
  final _hoursCtrl = TextEditingController();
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
    _contactCtrl.dispose();
    _hoursCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final s = await ref.read(gymRepositoryProvider).getSettings();
    if (mounted) {
      if (s != null) {
        _brandCtrl.text = (s['brand_color'] ?? '#FFD400').toString();
        _floorStyle = (s['floor_display_style'] ?? 'dial').toString();
        _contactCtrl.text = (s['contact_info'] ?? '').toString();
        _hoursCtrl.text = (s['working_hours'] ?? '').toString();
      }
      setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await ref.read(gymRepositoryProvider).saveSettings(
          brandColor: _brandCtrl.text.isEmpty ? '#FFD400' : _brandCtrl.text,
          floorDisplayStyle: _floorStyle,
          contactInfo: _contactCtrl.text,
          workingHours: _hoursCtrl.text,
        );
    ref.read(brandHexProvider.notifier).state = _brandCtrl.text.trim();
    if (mounted) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ الإعدادات بنجاح ✅')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (_loading) return const Center(child: CircularProgressIndicator());

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 640),
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('إعدادات الجيم والنظام', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            TextField(controller: _brandCtrl, decoration: const InputDecoration(labelText: 'لون الهوية (Brand Color Hex)')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: (_floorStyle == 'dial' || _floorStyle == 'bar') ? _floorStyle : 'dial',
              decoration: const InputDecoration(labelText: 'نمط عرض الإشغال (Floor Display Style)'),
              items: const [
                DropdownMenuItem(value: 'dial', child: Text('عداد دائري (Dial)')),
                DropdownMenuItem(value: 'bar', child: Text('شريط تقدم (Bar)')),
              ],
              onChanged: (v) => setState(() => _floorStyle = v ?? 'dial'),
            ),
            const SizedBox(height: 12),
            TextField(controller: _contactCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'بيانات التواصل')),
            const SizedBox(height: 12),
            TextField(controller: _hoursCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'ساعات العمل')),
            const SizedBox(height: 20),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(LucideIcons.save, size: 16),
                label: Text(_saving ? 'جاري الحفظ...' : 'حفظ الإعدادات'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
