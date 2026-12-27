import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/shared/widgets/table_action_button.dart';
import 'package:dumbbell_desktop/core/backup/encrypted_backup_engine.dart';
import 'package:dumbbell_desktop/core/sync/background_sync_engine.dart';
import 'package:dumbbell_desktop/shared/widgets/ds_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Sync Control Center, Conflicts Viewer, Secondary USB/Drive Backup Mirror, & Hardware License Info.
class SyncAndBackupScreen extends ConsumerStatefulWidget {
  const SyncAndBackupScreen({super.key});

  @override
  ConsumerState<SyncAndBackupScreen> createState() => _SyncAndBackupScreenState();
}

class _SyncAndBackupScreenState extends ConsumerState<SyncAndBackupScreen> {
  final _secondaryPathCtrl = TextEditingController();
  List<BackupRecord> _backups = [];
  String _machineId = '...';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(localDatabaseProvider);
    final backups = await ref.read(backupEngineProvider).listBackups();
    final mid = await ref.read(machineIdProvider).getMachineId();
    final sec = (await db.getState('backup_secondary_path')) ?? '';
    if (mounted) {
      setState(() {
        _backups = backups;
        _machineId = mid;
        _secondaryPathCtrl.text = sec;
      });
    }
  }

  Future<void> _backupNow() async {
    setState(() => _busy = true);
    try {
      await ref.read(localDatabaseProvider).setState('backup_secondary_path', _secondaryPathCtrl.text.trim());
      final rec = await ref.read(backupEngineProvider).createBackup(label: 'manual');
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم إنشاء نسخة مشفرة: ${rec.filename}${rec.secondaryCopied ? ' (+ نسخة خارجية ✅)' : ''}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final syncEngine = ref.watch(syncEngineProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<SyncHealthSnapshot>(
            valueListenable: syncEngine.health,
            builder: (context, snap, _) => Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: t.sheet,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.rule),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('محرك التزامن الخلفي (Zero-Conflict Background Sync)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      const Spacer(),
                      Text('Machine ID: $_machineId', style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('الوضع: ${snap.mode} • عمليات بانتظار الرفع: ${snap.pendingOutbox} • تعارضات معلقة: ${snap.pendingConflicts}'),
                  Text('آخر مزامنة: ${snap.lastSyncedAt ?? '—'} • آخر فحص SHA-256: ${snap.lastChecksumAt ?? '—'}', style: TextStyle(fontSize: 12, color: t.ink3)),
                  if (snap.mode == 'sync') ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        FilledButton.icon(
                          onPressed: () => syncEngine.syncNow(),
                          icon: const Icon(LucideIcons.refreshCw, size: 16),
                          label: const Text('مزامنة فورية الآن'),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final healed = await syncEngine.verifyAndSelfHeal();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(healed == 0 ? 'تطابق 100% مع السحابة ✅' : 'تمت مصالحة وإصلاح $healed صف تلقائياً ✅')),
                              );
                            }
                          },
                          icon: const Icon(LucideIcons.shieldCheck, size: 16),
                          label: const Text('فحص وتطابق SHA-256'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Encrypted Backups Panel
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: t.sheet,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: t.rule.withValues(alpha: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('النسخ الاحتياطي المشفر التلقائي (AES-256-GCM + SHA-256)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _secondaryPathCtrl,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'مسار النسخ الاحتياطي الثانوي (فلاشة USB أو D:\\DumbbellBackups)',
                          hintText: r'D:\DumbbellBackups',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : _backupNow,
                      icon: const Icon(LucideIcons.hardDriveDownload, size: 16),
                      label: Text(_busy ? 'جاري الحفظ...' : 'نسخة مشفرة الآن'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_backups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('لا توجد نسخ احتياطية بعد.', style: TextStyle(color: t.ink3)),
                  )
                else
                  DataTable(
                    columns: const [
                      DataColumn(label: Text('الملف المشفر')),
                      DataColumn(label: Text('التاريخ')),
                      DataColumn(label: Text('الحجم')),
                      DataColumn(label: Text('نسخة خارجية')),
                      DataColumn(label: Text('إجراءات')),
                    ],
                    rows: _backups.map((b) => DataRow(cells: [
                      DataCell(Text(b.filename, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
                      DataCell(Text(fmtShortDateTime(b.createdAt))),
                      DataCell(Text('${(b.sizeBytes / 1024).toStringAsFixed(1)} KB')),
                      DataCell(Text(b.secondaryCopied ? '✅ محفوظة' : '—')),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TableActionButton(
                              label: 'فحص',
                              icon: LucideIcons.shieldCheck,
                              tone: TableActionTone.neutral,
                              onPressed: () async {
                                final ok = await ref.read(backupEngineProvider).verifyBackup(b.path);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(ok ? 'النسخة سليمة ومشفرة 100% ✅' : 'تحذير: الملف تالف ❌')),
                                  );
                                }
                              },
                            ),
                            const SizedBox(width: 6),
                            TableActionButton(
                              label: 'استعادة',
                              icon: LucideIcons.rotateCcw,
                              tone: TableActionTone.caution,
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      setState(() => _busy = true);
                                      try {
                                        await ref.read(backupEngineProvider).restoreBackup(b.path);
                                        await _load();
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('تمت الاستعادة الآمنة بنجاح (مع حفظ نسخة أمان تلقائياً) ✅')),
                                          );
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text('فشلت الاستعادة: $e')),
                                          );
                                        }
                                      } finally {
                                        if (mounted) setState(() => _busy = false);
                                      }
                                    },
                            ),
                          ],
                        ),
                      ),
                    ])).toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
