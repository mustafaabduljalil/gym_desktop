import 'dart:io';
import 'package:dumbbell_desktop/app/config/app_config.dart';
import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Employee Login Screen (100% Offline via SQLite Bcrypt hash, matching Web Login).
/// In Standalone mode with 0 users, prompts to create the initial Admin account.
class StaffLoginScreen extends ConsumerStatefulWidget {
  const StaffLoginScreen({super.key});

  @override
  ConsumerState<StaffLoginScreen> createState() => _StaffLoginScreenState();
}

class _StaffLoginScreenState extends ConsumerState<StaffLoginScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _loading = false;
  bool _checkingUsers = true;
  bool _needsInitialAdmin = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkUsers();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkUsers() async {
    final hasUsers = await ref.read(gymRepositoryProvider).hasAnyStaffUsers();
    if (mounted) {
      setState(() {
        _needsInitialAdmin = !hasUsers;
        _checkingUsers = false;
      });
    }
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(gymRepositoryProvider);
      final Map<String, Object?> user;
      if (_needsInitialAdmin) {
        if (_nameCtrl.text.trim().isEmpty || _emailCtrl.text.trim().isEmpty || _passwordCtrl.text.length < 4) {
          throw Exception('يرجى إدخال الاسم والبريد وكلمة مرور لا تقل عن 4 أحرف.');
        }
        user = await repo.createInitialAdminUser(
          name: _nameCtrl.text,
          email: _emailCtrl.text,
          password: _passwordCtrl.text,
        );
      } else {
        user = await repo.authenticateStaff(
          identifier: _emailCtrl.text,
          password: _passwordCtrl.text,
        );
      }
      if (mounted) {
        ref.read(currentUserProvider.notifier).state = user;
      }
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
    final gymName = ref.watch(gymNameProvider);
    final gymLogoPath = ref.watch(gymLogoPathProvider);
    final gymLogoUrl = ref.watch(gymLogoUrlProvider);

    return Scaffold(
      backgroundColor: t.side,
      body: Center(
        child: Container(
          width: 460,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: t.sheet,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: t.rule),
            boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 36, offset: Offset(0, 14))],
          ),
          child: _checkingUsers
              ? const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                          clipBehavior: Clip.antiAlias,
                          child: (gymLogoPath != null && gymLogoPath.isNotEmpty && File(gymLogoPath).existsSync())
                              ? Image.file(File(gymLogoPath), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(LucideIcons.dumbbell, color: t.accentInk, size: 24))
                              : (gymLogoUrl != null && gymLogoUrl.isNotEmpty)
                                  ? Image.network(
                                      (gymLogoUrl.startsWith('http://') || gymLogoUrl.startsWith('https://'))
                                          ? gymLogoUrl
                                          : '${AppConfig.defaultCloudUrl}${gymLogoUrl.startsWith('/') ? '' : '/'}$gymLogoUrl',
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Icon(LucideIcons.dumbbell, color: t.accentInk, size: 24),
                                    )
                                  : Icon(LucideIcons.dumbbell, color: t.accentInk, size: 24),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(gymName, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                              Text(
                                _needsInitialAdmin ? 'إعداد حساب المدير الأول (أوفلاين)' : 'تسجيل دخول الموظف',
                                style: TextStyle(fontSize: 12, color: t.ink3, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (_needsInitialAdmin) ...[
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم المدير بالكامل *',
                          prefixIcon: Icon(LucideIcons.user, size: 18),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: _needsInitialAdmin ? 'البريد الإلكتروني *' : 'البريد الإلكتروني أو الهاتف *',
                        prefixIcon: const Icon(LucideIcons.mail, size: 18),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      onSubmitted: (_) => _loading ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'كلمة المرور *',
                        prefixIcon: const Icon(LucideIcons.lock, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff, size: 18),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: t.danger.withValues(alpha: 0.4)),
                        ),
                        child: Text(_error!, style: TextStyle(color: t.danger, fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ],
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: _loading ? null : _submit,
                      icon: Icon(_loading ? LucideIcons.loaderCircle : LucideIcons.logIn, size: 18),
                      label: Text(_loading
                          ? 'جاري التحقق...'
                          : (_needsInitialAdmin ? 'إنشاء الحساب والدخول' : 'دخول إلى لوحة التحكم')),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'يعمل التحقق محلياً (أوفلاين) وتُسجّل كل عمليات الدخول في سجل النشاطات.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: t.ink3),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
