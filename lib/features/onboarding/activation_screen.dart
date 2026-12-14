import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// First-run Activation Screen:
/// Requires internet ONCE (5 seconds) to bind Activation Key to this PC's Hardware Machine ID,
/// download the signed Ed25519 offline license + gym branding/snapshot, and thereafter runs 100% offline!
class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({super.key});

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  final _cloudUrlCtrl = TextEditingController(text: AppConfig.defaultCloudUrl);
  final _keyCtrl = TextEditingController();
  final _gymNameCtrl = TextEditingController();

  String _machineId = '...';
  bool _loading = false;
  String? _progressText;
  double _progressRatio = 0.0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMachineId();
  }

  Future<void> _loadMachineId() async {
    final id = await ref.read(machineIdProvider).getMachineId();
    if (mounted) setState(() => _machineId = id);
  }

  Future<void> _activate() async {
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'يرجى إدخال كود التفعيل الصادر من لوحة السوبر أدمن.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _progressText = 'جاري الاتصال بالسيرفر...';
      _progressRatio = 0.03;
    });

    try {
      final result = await ref.read(syncEngineProvider).activateWithKey(
            cloudUrl: _cloudUrlCtrl.text.trim(),
            activationKey: key,
            gymName: _gymNameCtrl.text.trim().isEmpty ? null : _gymNameCtrl.text.trim(),
            onProgressDetail: (pct, label) {
              if (mounted) {
                setState(() {
                  _progressRatio = pct;
                  _progressText = label;
                });
              }
            },
          );

      final mode = (result['mode'] as String?) ?? 'standalone';
      final gymName = (result['gym_name'] as String?) ?? 'Dumbbell Gym';
      final syncData = (result['sync'] as Map?)?.cast<String, dynamic>();
      final brandColor = ((syncData?['tenant'] as Map?)?['brand_color'] as String?) ?? '#FFD400';
      final branchUuid = syncData?['branch_uuid']?.toString();
      final db = ref.read(localDatabaseProvider);
      final savedLogoUrl = await db.getState('gym_logo_url');
      final savedLogoPath = await db.getState('gym_logo_path');

      ref.read(desktopModeProvider.notifier).state = mode;
      ref.read(gymNameProvider.notifier).state = gymName;
      ref.read(brandHexProvider.notifier).state = brandColor;
      ref.read(gymLogoUrlProvider.notifier).state =
          (savedLogoUrl != null && savedLogoUrl.isNotEmpty) ? savedLogoUrl : null;
      ref.read(gymLogoPathProvider.notifier).state =
          (savedLogoPath != null && savedLogoPath.isNotEmpty) ? savedLogoPath : null;
      ref.read(deviceBranchUuidProvider.notifier).state =
          (branchUuid != null && branchUuid.isNotEmpty) ? branchUuid : null;
      ref.read(isActivatedProvider.notifier).state = true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;

    return Scaffold(
      backgroundColor: t.side,
      body: Center(
        child: Container(
          width: 520,
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: t.sheet,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.rule),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 44,
                      height: 44,
                      errorBuilder: (_, __, ___) => Container(
                        width: 44,
                        height: 44,
                        color: t.accent,
                        alignment: Alignment.center,
                        child: Text('D', style: TextStyle(fontWeight: FontWeight.w900, color: t.accentInk, fontSize: 22)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('تفعيل Dumbbell Desktop', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        Text('تفعيل آمن لمرة واحدة — يعمل بعدها أوفلاين بالكامل', style: TextStyle(fontSize: 12, color: t.ink3)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Hardware Machine ID Banner
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: t.paper,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.rule),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.shieldCheck, size: 18, color: t.success),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('بصمة هذا الجهاز (Hardware ID)', style: TextStyle(fontSize: 11, color: t.ink3)),
                          SelectableText(_machineId, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 13)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'نسخ البصمة',
                      icon: const Icon(LucideIcons.copy, size: 16),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _machineId));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم نسخ بصمة الجهاز')),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              TextField(
                controller: _keyCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'كود التفعيل (Activation Key)',
                  hintText: 'DMB-KEY-XXXX-XXXX',
                  prefixIcon: Icon(LucideIcons.keyRound, size: 18),
                ),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _gymNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الجيم (اختياري للنسخة المستقلة)',
                  hintText: 'مثال: Iron Gym',
                  prefixIcon: Icon(LucideIcons.building2, size: 18),
                ),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _cloudUrlCtrl,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  labelText: 'رابط سيرفر Dumbbell السحابي',
                  prefixIcon: Icon(LucideIcons.globe, size: 18),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: t.danger.withValues(alpha: 0.4)),
                  ),
                  child: Text(_error!, style: TextStyle(color: t.danger, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],

              if (_loading && _progressText != null) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: Text(_progressText!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink2))),
                    Text('${(_progressRatio * 100).round()}%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.accent)),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: _progressRatio,
                    minHeight: 10,
                    backgroundColor: t.paper,
                    color: t.accent,
                  ),
                ),
              ],

              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: _loading ? null : _activate,
                icon: const Icon(LucideIcons.zap, size: 18),
                label: Text(_loading ? 'جاري التفعيل...' : 'تفعيل النسخة وبدء التشغيل'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
