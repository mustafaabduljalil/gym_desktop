import 'dart:async';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Workout Programs & Exercises Library (matching /dashboard/programs & /dashboard/exercises)
class WorkoutAndExercisesScreen extends ConsumerStatefulWidget {
  const WorkoutAndExercisesScreen({super.key});

  @override
  ConsumerState<WorkoutAndExercisesScreen> createState() => _WorkoutAndExercisesScreenState();
}

class _WorkoutAndExercisesScreenState extends ConsumerState<WorkoutAndExercisesScreen> {
  List<Map<String, Object?>> _programs = [];
  List<Map<String, Object?>> _exercises = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('programs') || t.contains('exercises')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(gymRepositoryProvider);
    final p = await repo.listPrograms();
    final e = await repo.listExercises();
    if (mounted) setState(() { _programs = p; _exercises = e; });
  }

  Future<void> _openProgramDialog([Map<String, Object?>? existing]) async {
    final trainers = await ref.read(gymRepositoryProvider).listTrainers();
    if (!mounted) return;
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final descCtrl = TextEditingController(text: (existing?['description'] ?? '').toString());
    var coachUuid = existing?['coach_uuid']?.toString();
    var isPublic = existing == null || (existing['is_public'] as num?)?.toInt() != 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة برنامج تمرين' : 'تعديل برنامج التمرين', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم البرنامج *')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String?>(
                  initialValue: coachUuid,
                  decoration: const InputDecoration(labelText: 'المدرب المسؤول'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('عام')),
                    ...trainers.map((tr) => DropdownMenuItem<String?>(value: tr['sync_uuid'].toString(), child: Text((tr['name'] ?? '').toString()))),
                  ],
                  onChanged: (v) => setLocal(() => coachUuid = v),
                ),
                const SizedBox(height: 10),
                TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  value: isPublic,
                  onChanged: (v) => setLocal(() => isPublic = v),
                  title: const Text('متاح للعرض العام'),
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
                await ref.read(gymRepositoryProvider).saveProgram(
                      uuid: existing?['sync_uuid']?.toString(),
                      name: nameCtrl.text,
                      description: descCtrl.text,
                      coachUuid: coachUuid,
                      isPublic: isPublic,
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

  Future<void> _openExerciseDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final descCtrl = TextEditingController(text: (existing?['description'] ?? '').toString());
    var isActive = existing == null || (existing['is_active'] as num?)?.toInt() != 0;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة تمرين جديد' : 'تعديل التمرين', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم التمرين *')),
                const SizedBox(height: 10),
                TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'الشرح / التعليمات')),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  value: isActive,
                  onChanged: (v) => setLocal(() => isActive = v),
                  title: const Text('نشط'),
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
                await ref.read(gymRepositoryProvider).saveExercise(
                      uuid: existing?['sync_uuid']?.toString(),
                      name: nameCtrl.text,
                      description: descCtrl.text,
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
      child: DefaultTabController(
        length: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: TabBar(tabs: [Tab(text: 'برامج التدريب'), Tab(text: 'مكتبة التمارين')])),
                const SizedBox(width: 12),
                OutlinedButton.icon(onPressed: () => _openExerciseDialog(), icon: const Icon(LucideIcons.dumbbell, size: 16), label: const Text('إضافة تمرين')),
                const SizedBox(width: 8),
                FilledButton.icon(onPressed: () => _openProgramDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('برنامج جديد')),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TabBarView(
                children: [
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _programs.isEmpty
                        ? Center(child: Text('لا توجد برامج تدريب.', style: TextStyle(color: t.ink3)))
                        : ListView.separated(
                            itemCount: _programs.length,
                            separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                            itemBuilder: (_, i) {
                              final p = _programs[i];
                              return ListTile(
                                title: Text((p['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('${p['coach_name'] ?? 'عام'} · ${p['description'] ?? '—'}'),
                                trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openProgramDialog(p)),
                              );
                            },
                          ),
                  ),
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _exercises.isEmpty
                        ? Center(child: Text('لا توجد تمارين.', style: TextStyle(color: t.ink3)))
                        : ListView.separated(
                            itemCount: _exercises.length,
                            separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                            itemBuilder: (_, i) {
                              final e = _exercises[i];
                              return ListTile(
                                title: Text((e['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text((e['description'] ?? '—').toString()),
                                trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openExerciseDialog(e)),
                              );
                            },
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

/// Nutrition Programs & Meals Library (matching /dashboard/nutrition-programs & /dashboard/meals)
class NutritionAndMealsScreen extends ConsumerStatefulWidget {
  const NutritionAndMealsScreen({super.key});

  @override
  ConsumerState<NutritionAndMealsScreen> createState() => _NutritionAndMealsScreenState();
}

class _NutritionAndMealsScreenState extends ConsumerState<NutritionAndMealsScreen> {
  List<Map<String, Object?>> _programs = [];
  List<Map<String, Object?>> _meals = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('nutrition_programs') || t.contains('meals')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(gymRepositoryProvider);
    final p = await repo.listNutritionPrograms();
    final m = await repo.listMeals();
    if (mounted) setState(() { _programs = p; _meals = m; });
  }

  Future<void> _openProgramDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final descCtrl = TextEditingController(text: (existing?['description'] ?? '').toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'إضافة برنامج تغذية' : 'تعديل برنامج التغذية', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم البرنامج *')),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await ref.read(gymRepositoryProvider).saveNutritionProgram(
                    uuid: existing?['sync_uuid']?.toString(),
                    name: nameCtrl.text,
                    description: descCtrl.text,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Future<void> _openMealDialog([Map<String, Object?>? existing]) async {
    final nameCtrl = TextEditingController(text: (existing?['name'] ?? '').toString());
    final catCtrl = TextEditingController(text: (existing?['category'] ?? 'breakfast').toString());
    final descCtrl = TextEditingController(text: (existing?['description'] ?? '').toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'إضافة وجبة جديدة' : 'تعديل الوجبة', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'اسم الوجبة *')),
              const SizedBox(height: 10),
              TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'الفئة (breakfast / lunch / dinner / snack)')),
              const SizedBox(height: 10),
              TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'المكونات / السعرات')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              await ref.read(gymRepositoryProvider).saveMeal(
                    uuid: existing?['sync_uuid']?.toString(),
                    name: nameCtrl.text,
                    category: catCtrl.text,
                    description: descCtrl.text,
                  );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: DefaultTabController(
        length: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: TabBar(tabs: [Tab(text: 'برامج التغذية'), Tab(text: 'مكتبة الوجبات')])),
                const SizedBox(width: 12),
                OutlinedButton.icon(onPressed: () => _openMealDialog(), icon: const Icon(LucideIcons.salad, size: 16), label: const Text('إضافة وجبة')),
                const SizedBox(width: 8),
                FilledButton.icon(onPressed: () => _openProgramDialog(), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('برنامج تغذية')),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TabBarView(
                children: [
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _programs.isEmpty
                        ? Center(child: Text('لا توجد برامج تغذية.', style: TextStyle(color: t.ink3)))
                        : ListView.separated(
                            itemCount: _programs.length,
                            separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                            itemBuilder: (_, i) {
                              final p = _programs[i];
                              return ListTile(
                                title: Text((p['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text((p['description'] ?? '—').toString()),
                                trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openProgramDialog(p)),
                              );
                            },
                          ),
                  ),
                  Container(
                    decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
                    child: _meals.isEmpty
                        ? Center(child: Text('لا توجد وجبات.', style: TextStyle(color: t.ink3)))
                        : ListView.separated(
                            itemCount: _meals.length,
                            separatorBuilder: (_, __) => Divider(height: 1, color: t.rule),
                            itemBuilder: (_, i) {
                              final m = _meals[i];
                              return ListTile(
                                title: Text((m['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text('${m['category'] ?? '—'} · ${m['description'] ?? '—'}'),
                                trailing: IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openMealDialog(m)),
                              );
                            },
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

/// Work Times / Shifts Schedule Screen (synced with Laravel `worktime`)
class WorkTimesScreen extends ConsumerStatefulWidget {
  const WorkTimesScreen({super.key});

  @override
  ConsumerState<WorkTimesScreen> createState() => _WorkTimesScreenState();
}

class _WorkTimesScreenState extends ConsumerState<WorkTimesScreen> {
  List<Map<String, Object?>> _rows = [];
  StreamSubscription<Set<String>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = ref.read(localDatabaseProvider).onTablesChanged.listen((t) {
      if (t.contains('work_times')) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await ref.read(gymRepositoryProvider).listWorkTimes();
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _openDialog([Map<String, Object?>? existing]) async {
    final users = await ref.read(gymRepositoryProvider).listTeamUsers();
    if (!mounted || users.isEmpty) return;
    var userUuid = existing?['user_uuid']?.toString() ?? users.first['sync_uuid'].toString();
    var day = (existing?['day_of_week'] ?? 'saturday').toString();
    final startCtrl = TextEditingController(text: (existing?['start_time'] ?? '09:00').toString());
    final endCtrl = TextEditingController(text: (existing?['end_time'] ?? '17:00').toString());

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'إضافة وردية عمل' : 'تعديل الوردية', style: const TextStyle(fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: userUuid,
                  decoration: const InputDecoration(labelText: 'الموظف *'),
                  items: users.map((u) => DropdownMenuItem(value: u['sync_uuid'].toString(), child: Text((u['name'] ?? '').toString()))).toList(),
                  onChanged: (v) => setLocal(() => userUuid = v ?? userUuid),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: day,
                  decoration: const InputDecoration(labelText: 'اليوم'),
                  items: const [
                    DropdownMenuItem(value: 'saturday', child: Text('السبت')),
                    DropdownMenuItem(value: 'sunday', child: Text('الأحد')),
                    DropdownMenuItem(value: 'monday', child: Text('الإثنين')),
                    DropdownMenuItem(value: 'tuesday', child: Text('الثلاثاء')),
                    DropdownMenuItem(value: 'wednesday', child: Text('الأربعاء')),
                    DropdownMenuItem(value: 'thursday', child: Text('الخميس')),
                    DropdownMenuItem(value: 'friday', child: Text('الجمعة')),
                  ],
                  onChanged: (v) => setLocal(() => day = v ?? 'saturday'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: startCtrl, decoration: const InputDecoration(labelText: 'من (HH:MM)'))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: endCtrl, decoration: const InputDecoration(labelText: 'إلى (HH:MM)'))),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                await ref.read(gymRepositoryProvider).saveWorkTime(
                      uuid: existing?['sync_uuid']?.toString(),
                      userUuid: userUuid,
                      dayOfWeek: day,
                      startTime: startCtrl.text.trim(),
                      endTime: endCtrl.text.trim(),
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
              const Text('جدول الورديات (Work Times)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              FilledButton.icon(onPressed: () => _openDialog(), icon: const Icon(LucideIcons.calendarClock, size: 16), label: const Text('إضافة وردية')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              decoration: BoxDecoration(color: t.sheet, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.rule)),
              child: _rows.isEmpty
                  ? Center(child: Text('لا توجد ورديات مسجلة.', style: TextStyle(color: t.ink3)))
                  : SingleChildScrollView(
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('الموظف')),
                          DataColumn(label: Text('اليوم')),
                          DataColumn(label: Text('من')),
                          DataColumn(label: Text('إلى')),
                          DataColumn(label: Text('تعديل')),
                        ],
                        rows: _rows.map((r) => DataRow(cells: [
                          DataCell(Text((r['user_name'] ?? '—').toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                          DataCell(Text((r['day_of_week'] ?? '').toString())),
                          DataCell(Text((r['start_time'] ?? '').toString())),
                          DataCell(Text((r['end_time'] ?? '').toString())),
                          DataCell(IconButton(icon: const Icon(LucideIcons.pencil, size: 16), onPressed: () => _openDialog(r))),
                        ])).toList(),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
