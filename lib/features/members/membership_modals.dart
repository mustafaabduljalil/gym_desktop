import 'package:dumbbell_desktop/app/di/app_providers.dart';
import 'package:dumbbell_desktop/app/theme/dumbbell_theme.dart';
import 'package:dumbbell_desktop/core/printing/receipt_80mm_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class _PaymentMethodOption {
  const _PaymentMethodOption(this.value, this.label, this.icon);
  final int value;
  final String label;
  final IconData icon;
}

const _paymentMethods = [
  _PaymentMethodOption(1, 'كاش', LucideIcons.banknote),
  _PaymentMethodOption(2, 'إنستاباي', LucideIcons.zap),
  _PaymentMethodOption(3, 'محفظة إلكترونية', LucideIcons.smartphone),
  _PaymentMethodOption(4, 'تحويل بنكي', LucideIcons.building2),
];

class PaymentMethodSelector extends StatelessWidget {
  const PaymentMethodSelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('طريقة الدفع', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: t.ink2)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _paymentMethods.map((m) {
            final selected = m.value == value;
            return ChoiceChip(
              selected: selected,
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(m.icon, size: 15, color: selected ? t.accentInk : t.ink2),
                  const SizedBox(width: 6),
                  Text(m.label, style: TextStyle(fontWeight: FontWeight.w700, color: selected ? t.accentInk : t.ink)),
                ],
              ),
              selectedColor: t.accent,
              backgroundColor: t.paper,
              side: BorderSide(color: selected ? t.accent : t.rule),
              onSelected: (_) => onChanged(m.value),
            );
          }).toList(),
        ),
      ],
    );
  }
}

String _fmtDate(DateTime d) => d.toIso8601String().substring(0, 10);

DateTime _plusMonth(DateTime d) => DateTime(d.year, d.month + 1, d.day);

Future<bool> showMemberOnboardingModal(
  BuildContext context,
  WidgetRef ref, {
  bool defaultWithMembership = true,
}) async {
  final repo = ref.read(gymRepositoryProvider);
  final plans = await repo.listPlans();
  final trainers = await repo.listTrainers();
  final branches = await repo.listBranches();
  if (!context.mounted) return false;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _MemberOnboardingDialog(
      plans: plans,
      trainers: trainers,
      branches: branches,
      defaultWithMembership: defaultWithMembership,
    ),
  );

  if (result == null || !context.mounted) return false;
  final withMem = result['membership_uuid'] != null;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        withMem
            ? 'تم تسجيل العضو (${result['client_code']}) وتفعيل الاشتراك بنجاح ✅'
            : 'تم تسجيل العضو (${result['client_code']}) بنجاح ✅',
      ),
      action: withMem
          ? SnackBarAction(
              label: 'طباعة إيصال 80mm',
              onPressed: () {
                Receipt80mmService.printPaymentReceipt(
                  gymName: ref.read(gymNameProvider),
                  memberName: (result['member_name'] ?? '').toString(),
                  memberCode: (result['client_code'] ?? '').toString(),
                  planName: (result['plan_name'] ?? 'اشتراك').toString(),
                  totalPrice: (result['total_price'] as num?)?.toDouble() ?? 0,
                  paidNow: (result['paid_now'] as num?)?.toDouble() ?? 0,
                  remaining: (result['remaining'] as num?)?.toDouble() ?? 0,
                  endDate: (result['end_date'] ?? '').toString(),
                  receiptRef: (result['membership_code'] ?? '').toString(),
                );
              },
            )
          : null,
    ),
  );
  return true;
}

class _MemberOnboardingDialog extends ConsumerStatefulWidget {
  const _MemberOnboardingDialog({
    required this.plans,
    required this.trainers,
    required this.branches,
    required this.defaultWithMembership,
  });

  final List<Map<String, Object?>> plans;
  final List<Map<String, Object?>> trainers;
  final List<Map<String, Object?>> branches;
  final bool defaultWithMembership;

  @override
  ConsumerState<_MemberOnboardingDialog> createState() => _MemberOnboardingDialogState();
}

class _MemberOnboardingDialogState extends ConsumerState<_MemberOnboardingDialog> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _whatsappCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _manualPriceCtrl = TextEditingController(text: '1000');
  final _manualDaysCtrl = TextEditingController(text: '30');

  late bool _withMembership = widget.defaultWithMembership;
  String? _gender;
  String? _branchUuid;
  String? _planUuid;
  String? _trainerUuid;
  String _membershipType = 'mix';
  DateTime _startDate = DateTime.now();
  bool _isInstallment = false;
  late DateTime _dueDate = _plusMonth(DateTime.now());
  int _paymentMethod = 1;
  bool _checkInImmediately = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.branches.isNotEmpty) {
      _branchUuid = widget.branches.first['sync_uuid']?.toString();
    }
    if (widget.plans.isNotEmpty) {
      final first = widget.plans.first;
      _planUuid = first['sync_uuid']?.toString();
      _paidCtrl.text = ((first['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0);
    } else {
      _paidCtrl.text = _manualPriceCtrl.text;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _whatsappCtrl.dispose();
    _notesCtrl.dispose();
    _paidCtrl.dispose();
    _manualPriceCtrl.dispose();
    _manualDaysCtrl.dispose();
    super.dispose();
  }

  Map<String, Object?>? get _selectedPlan {
    if (_planUuid == null) return null;
    for (final p in widget.plans) {
      if (p['sync_uuid']?.toString() == _planUuid) return p;
    }
    return null;
  }

  double get _effectiveTotal {
    final p = _selectedPlan;
    if (p != null) return (p['price'] as num?)?.toDouble() ?? 0.0;
    return double.tryParse(_manualPriceCtrl.text) ?? 0.0;
  }

  int get _effectiveDays {
    final p = _selectedPlan;
    if (p != null) return (p['duration_days'] as num?)?.toInt() ?? 30;
    return int.tryParse(_manualDaysCtrl.text) ?? 30;
  }

  Future<void> _pickDate({required bool isDue}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isDue ? _dueDate : _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        if (isDue) {
          _dueDate = picked;
        } else {
          _startDate = picked;
          if (_isInstallment) _dueDate = _plusMonth(picked);
        }
      });
    }
  }

  Future<void> _submit() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = 'يرجى إدخال اسم العضو بالكامل.');
      return;
    }
    if (_phoneCtrl.text.trim().isEmpty) {
      setState(() => _error = 'يرجى إدخال رقم الهاتف.');
      return;
    }
    if (_withMembership && widget.plans.isNotEmpty && _selectedPlan == null) {
      setState(() => _error = 'يرجى اختيار الباقة.');
      return;
    }

    final total = _effectiveTotal;
    final paid = _isInstallment ? (double.tryParse(_paidCtrl.text) ?? 0.0) : total;
    if (_withMembership && paid > total + 0.01) {
      setState(() => _error = 'المبلغ المدفوع لا يمكن أن يتجاوز إجمالي الباقة.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final plan = _selectedPlan;
      final res = await ref.read(gymRepositoryProvider).quickRegisterMember(
            fullName: _nameCtrl.text,
            phone: _phoneCtrl.text,
            whatsapp: _whatsappCtrl.text,
            gender: _gender,
            branchUuid: _branchUuid,
            totalPrice: total,
            paidNow: paid,
            durationDays: _effectiveDays,
            planUuid: plan?['sync_uuid']?.toString(),
            categoryUuid: plan?['membership_category_uuid']?.toString(),
            trainerUuid: _trainerUuid,
            membershipType: _membershipType,
            startDateIso: _fmtDate(_startDate),
            forceInstallment: _isInstallment && (total - paid) > 0.01,
            dueDateIso: _fmtDate(_dueDate),
            paymentMethod: _paymentMethod,
            totalSessions: (plan?['has_limited_sessions'] == 1)
                ? (plan?['sessions_count'] as num?)?.toInt()
                : null,
            invitationLimit: (plan?['invitation_limit'] as num?)?.toInt() ?? 0,
            notes: _notesCtrl.text,
            withMembership: _withMembership,
            checkInImmediately: _checkInImmediately,
          );

      if (mounted) {
        Navigator.pop(context, {
          ...res,
          'member_name': _nameCtrl.text.trim(),
          'plan_name': plan?['name']?.toString() ?? '$_effectiveDays يوم',
          'total_price': total,
          'paid_now': paid,
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final endDate = _startDate.add(Duration(days: _effectiveDays));
    final total = _effectiveTotal;
    final paid = _isInstallment ? (double.tryParse(_paidCtrl.text) ?? 0.0) : total;
    final remaining = (total - paid).clamp(0.0, double.infinity);

    return AlertDialog(
      title: const Text('تسجيل عضو جديد', style: TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(labelText: 'اسم العضو بالكامل *'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'رقم الهاتف *'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _whatsappCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'واتساب (اختياري)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _gender,
                      decoration: const InputDecoration(labelText: 'النوع'),
                      items: const [
                        DropdownMenuItem(value: null, child: Text('غير محدد')),
                        DropdownMenuItem(value: 'male', child: Text('ذكر')),
                        DropdownMenuItem(value: 'female', child: Text('أنثى')),
                      ],
                      onChanged: (v) => setState(() => _gender = v),
                    ),
                  ),
                  if (widget.branches.length > 1) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _branchUuid,
                        decoration: const InputDecoration(labelText: 'الفرع'),
                        items: widget.branches
                            .map((b) => DropdownMenuItem(
                                  value: b['sync_uuid'].toString(),
                                  child: Text((b['name'] ?? '').toString()),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _branchUuid = v),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                value: _withMembership,
                onChanged: (v) => setState(() => _withMembership = v),
                title: const Text('تفعيل اشتراك مع التسجيل', style: TextStyle(fontWeight: FontWeight.w800)),
                contentPadding: EdgeInsets.zero,
              ),
              if (_withMembership) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.paper,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: t.rule),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.plans.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: _planUuid,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'الباقة *'),
                          items: widget.plans.map((p) {
                            final price = (p['price'] as num?)?.toDouble() ?? 0;
                            final days = (p['duration_days'] as num?)?.toInt() ?? 30;
                            return DropdownMenuItem(
                              value: p['sync_uuid'].toString(),
                              child: Text('${p['name']} ($days يوم) — ${price.toStringAsFixed(0)} ج.م'),
                            );
                          }).toList(),
                          onChanged: (v) {
                            setState(() {
                              _planUuid = v;
                              final p = _selectedPlan;
                              if (p != null && !_isInstallment) {
                                _paidCtrl.text = ((p['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0);
                              }
                            });
                          },
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _manualPriceCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'سعر الباقة (ج.م)'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _manualDaysCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'المدة (يوم)'),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              initialValue: _trainerUuid,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'الكابتن / المدرب'),
                              items: [
                                const DropdownMenuItem<String?>(value: null, child: Text('بدون مدرب')),
                                ...widget.trainers.map((tr) => DropdownMenuItem<String?>(
                                      value: tr['sync_uuid'].toString(),
                                      child: Text((tr['name'] ?? '').toString()),
                                    )),
                              ],
                              onChanged: (v) => setState(() => _trainerUuid = v),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _membershipType,
                              decoration: const InputDecoration(labelText: 'نوع الاشتراك'),
                              items: const [
                                DropdownMenuItem(value: 'mix', child: Text('مختلط (Mix)')),
                                DropdownMenuItem(value: 'female', child: Text('سيدات (Female)')),
                              ],
                              onChanged: (v) => setState(() => _membershipType = v ?? 'mix'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => _pickDate(isDue: false),
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: 'تاريخ البداية',
                                  suffixIcon: Icon(LucideIcons.calendar, size: 16),
                                ),
                                child: Text(_fmtDate(_startDate)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: InputDecorator(
                              decoration: const InputDecoration(labelText: 'تاريخ الانتهاء المتوقع'),
                              child: Text(_fmtDate(endDate), style: TextStyle(color: t.ink2, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: _isInstallment,
                        onChanged: (v) {
                          setState(() {
                            _isInstallment = v ?? false;
                            if (!_isInstallment) {
                              _paidCtrl.text = total.toStringAsFixed(0);
                            } else {
                              _dueDate = _plusMonth(_startDate);
                            }
                          });
                        },
                        title: const Text('دفع بالتقسيط (يوجد مبلغ متبقي)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      if (_isInstallment) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _paidCtrl,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(labelText: 'المدفوع الآن (ج.م) *'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: InkWell(
                                onTap: () => _pickDate(isDue: true),
                                child: InputDecorator(
                                  decoration: const InputDecoration(
                                    labelText: 'تاريخ استحقاق المتبقي *',
                                    suffixIcon: Icon(LucideIcons.calendarClock, size: 16),
                                  ),
                                  child: Text(_fmtDate(_dueDate)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'الإجمالي: ${total.toStringAsFixed(0)} ج.م  •  المتبقي: ${remaining.toStringAsFixed(0)} ج.م',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: remaining > 0 ? t.caution : t.success),
                        ),
                      ],
                      const SizedBox(height: 10),
                      PaymentMethodSelector(
                        value: _paymentMethod,
                        onChanged: (v) => setState(() => _paymentMethod = v),
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: _checkInImmediately,
                        onChanged: (v) => setState(() => _checkInImmediately = v ?? false),
                        title: const Text('تسجيل دخول للعضو فور الحفظ', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: t.danger, fontWeight: FontWeight.w700, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _submitting ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text(_submitting ? 'جاري الحفظ...' : 'حفظ وتسجيل'),
        ),
      ],
    );
  }
}

Future<bool> showAddMembershipModal(
  BuildContext context,
  WidgetRef ref, {
  Map<String, Object?>? initialClient,
}) async {
  final repo = ref.read(gymRepositoryProvider);
  final plans = await repo.listPlans();
  final trainers = await repo.listTrainers();
  final branches = await repo.listBranches();
  if (!context.mounted) return false;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _AddMembershipDialog(
      plans: plans,
      trainers: trainers,
      branches: branches,
      initialClient: initialClient,
    ),
  );

  if (result == null || !context.mounted) return false;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('تم تفعيل الاشتراك (${result['membership_code']}) بنجاح ✅'),
      action: SnackBarAction(
        label: 'طباعة إيصال 80mm',
        onPressed: () {
          Receipt80mmService.printPaymentReceipt(
            gymName: ref.read(gymNameProvider),
            memberName: (result['member_name'] ?? '').toString(),
            memberCode: (result['client_code'] ?? '').toString(),
            planName: (result['plan_name'] ?? 'اشتراك').toString(),
            totalPrice: (result['total_price'] as num?)?.toDouble() ?? 0,
            paidNow: (result['paid_now'] as num?)?.toDouble() ?? 0,
            remaining: (result['remaining'] as num?)?.toDouble() ?? 0,
            endDate: (result['end_date'] ?? '').toString(),
            receiptRef: (result['membership_code'] ?? '').toString(),
          );
        },
      ),
    ),
  );
  return true;
}

class _AddMembershipDialog extends ConsumerStatefulWidget {
  const _AddMembershipDialog({
    required this.plans,
    required this.trainers,
    required this.branches,
    this.initialClient,
  });

  final List<Map<String, Object?>> plans;
  final List<Map<String, Object?>> trainers;
  final List<Map<String, Object?>> branches;
  final Map<String, Object?>? initialClient;

  @override
  ConsumerState<_AddMembershipDialog> createState() => _AddMembershipDialogState();
}

class _AddMembershipDialogState extends ConsumerState<_AddMembershipDialog> {
  final _searchCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _manualPriceCtrl = TextEditingController(text: '1000');
  final _manualDaysCtrl = TextEditingController(text: '30');

  Map<String, Object?>? _selectedClient;
  List<Map<String, Object?>> _hits = [];
  String? _branchUuid;
  String? _planUuid;
  String? _trainerUuid;
  String _membershipType = 'mix';
  DateTime _startDate = DateTime.now();
  bool _isInstallment = false;
  late DateTime _dueDate = _plusMonth(DateTime.now());
  int _paymentMethod = 1;
  bool _checkInImmediately = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedClient = widget.initialClient;
    if (widget.branches.isNotEmpty) {
      _branchUuid = widget.branches.first['sync_uuid']?.toString();
    }
    if (widget.plans.isNotEmpty) {
      final first = widget.plans.first;
      _planUuid = first['sync_uuid']?.toString();
      _paidCtrl.text = ((first['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0);
    } else {
      _paidCtrl.text = _manualPriceCtrl.text;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    _manualPriceCtrl.dispose();
    _manualDaysCtrl.dispose();
    super.dispose();
  }

  Map<String, Object?>? get _selectedPlan {
    if (_planUuid == null) return null;
    for (final p in widget.plans) {
      if (p['sync_uuid']?.toString() == _planUuid) return p;
    }
    return null;
  }

  double get _effectiveTotal {
    final p = _selectedPlan;
    if (p != null) return (p['price'] as num?)?.toDouble() ?? 0.0;
    return double.tryParse(_manualPriceCtrl.text) ?? 0.0;
  }

  int get _effectiveDays {
    final p = _selectedPlan;
    if (p != null) return (p['duration_days'] as num?)?.toInt() ?? 30;
    return int.tryParse(_manualDaysCtrl.text) ?? 30;
  }

  Future<void> _onSearch(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _hits = []);
      return;
    }
    final rows = await ref.read(gymRepositoryProvider).searchMembers(q, limit: 8);
    if (mounted) setState(() => _hits = rows);
  }

  Future<void> _pickDate({required bool isDue}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isDue ? _dueDate : _startDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      setState(() {
        if (isDue) {
          _dueDate = picked;
        } else {
          _startDate = picked;
          if (_isInstallment) _dueDate = _plusMonth(picked);
        }
      });
    }
  }

  Future<void> _submit() async {
    if (_selectedClient == null) {
      setState(() => _error = 'يرجى اختيار العضو أولاً.');
      return;
    }
    final total = _effectiveTotal;
    final paid = _isInstallment ? (double.tryParse(_paidCtrl.text) ?? 0.0) : total;
    if (paid > total + 0.01) {
      setState(() => _error = 'المبلغ المدفوع لا يمكن أن يتجاوز إجمالي الباقة.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final plan = _selectedPlan;
      final client = _selectedClient!;
      final res = await ref.read(gymRepositoryProvider).createMembershipForClient(
            clientUuid: client['sync_uuid'].toString(),
            clientName: (client['full_name'] ?? '').toString(),
            totalPrice: total,
            paidNow: paid,
            durationDays: _effectiveDays,
            branchUuid: _branchUuid,
            planUuid: plan?['sync_uuid']?.toString(),
            categoryUuid: plan?['membership_category_uuid']?.toString(),
            trainerUuid: _trainerUuid,
            membershipType: _membershipType,
            startDateIso: _fmtDate(_startDate),
            isInstallment: _isInstallment && (total - paid) > 0.01,
            dueDateIso: _fmtDate(_dueDate),
            paymentMethod: _paymentMethod,
            totalSessions: (plan?['has_limited_sessions'] == 1)
                ? (plan?['sessions_count'] as num?)?.toInt()
                : null,
            invitationLimit: (plan?['invitation_limit'] as num?)?.toInt() ?? 0,
            notes: _notesCtrl.text,
            checkInImmediately: _checkInImmediately,
          );

      if (mounted) {
        Navigator.pop(context, {
          ...res,
          'member_name': (client['full_name'] ?? '').toString(),
          'client_code': (client['code'] ?? '').toString(),
          'plan_name': plan?['name']?.toString() ?? '$_effectiveDays يوم',
          'total_price': total,
          'paid_now': paid,
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final endDate = _startDate.add(Duration(days: _effectiveDays));
    final total = _effectiveTotal;
    final paid = _isInstallment ? (double.tryParse(_paidCtrl.text) ?? 0.0) : total;
    final remaining = (total - paid).clamp(0.0, double.infinity);

    return AlertDialog(
      title: const Text('إضافة / تجديد اشتراك', style: TextStyle(fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_selectedClient != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: t.paper,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.rule),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((_selectedClient!['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text('${_selectedClient!['phone'] ?? ''} · ${_selectedClient!['code'] ?? ''}', style: TextStyle(fontSize: 12, color: t.ink3)),
                          ],
                        ),
                      ),
                      if (widget.initialClient == null)
                        IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () => setState(() {
                            _selectedClient = null;
                            _searchCtrl.clear();
                          }),
                        ),
                    ],
                  ),
                )
              else ...[
                TextField(
                  controller: _searchCtrl,
                  onChanged: _onSearch,
                  decoration: const InputDecoration(
                    labelText: 'ابحث عن العضو بالاسم أو الهاتف أو الكود *',
                    prefixIcon: Icon(LucideIcons.search, size: 16),
                  ),
                ),
                if (_hits.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    constraints: const BoxConstraints(maxHeight: 160),
                    decoration: BoxDecoration(
                      color: t.paper,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.rule),
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _hits.length,
                      itemBuilder: (ctx, i) {
                        final h = _hits[i];
                        return ListTile(
                          dense: true,
                          title: Text((h['full_name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                          trailing: Text((h['phone'] ?? '').toString(), style: TextStyle(fontSize: 12, color: t.ink3)),
                          onTap: () => setState(() {
                            _selectedClient = h;
                            _hits = [];
                          }),
                        );
                      },
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              if (widget.plans.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: _planUuid,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الباقة *'),
                  items: widget.plans.map((p) {
                    final price = (p['price'] as num?)?.toDouble() ?? 0;
                    final days = (p['duration_days'] as num?)?.toInt() ?? 30;
                    return DropdownMenuItem(
                      value: p['sync_uuid'].toString(),
                      child: Text('${p['name']} ($days يوم) — ${price.toStringAsFixed(0)} ج.م'),
                    );
                  }).toList(),
                  onChanged: (v) {
                    setState(() {
                      _planUuid = v;
                      final p = _selectedPlan;
                      if (p != null && !_isInstallment) {
                        _paidCtrl.text = ((p['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0);
                      }
                    });
                  },
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualPriceCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'سعر الباقة (ج.م)'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _manualDaysCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'المدة (يوم)'),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _trainerUuid,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الكابتن / المدرب'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('بدون مدرب')),
                        ...widget.trainers.map((tr) => DropdownMenuItem<String?>(
                              value: tr['sync_uuid'].toString(),
                              child: Text((tr['name'] ?? '').toString()),
                            )),
                      ],
                      onChanged: (v) => setState(() => _trainerUuid = v),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _membershipType,
                      decoration: const InputDecoration(labelText: 'نوع الاشتراك'),
                      items: const [
                        DropdownMenuItem(value: 'mix', child: Text('مختلط (Mix)')),
                        DropdownMenuItem(value: 'female', child: Text('سيدات (Female)')),
                      ],
                      onChanged: (v) => setState(() => _membershipType = v ?? 'mix'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _pickDate(isDue: false),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'تاريخ البداية',
                          suffixIcon: Icon(LucideIcons.calendar, size: 16),
                        ),
                        child: Text(_fmtDate(_startDate)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'تاريخ الانتهاء'),
                      child: Text(_fmtDate(endDate), style: TextStyle(color: t.ink2, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _isInstallment,
                onChanged: (v) {
                  setState(() {
                    _isInstallment = v ?? false;
                    if (!_isInstallment) {
                      _paidCtrl.text = total.toStringAsFixed(0);
                    } else {
                      _dueDate = _plusMonth(_startDate);
                    }
                  });
                },
                title: const Text('دفع بالتقسيط (يوجد مبلغ متبقي)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (_isInstallment) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _paidCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'المدفوع الآن (ج.م) *'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => _pickDate(isDue: true),
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'تاريخ استحقاق المتبقي *',
                            suffixIcon: Icon(LucideIcons.calendarClock, size: 16),
                          ),
                          child: Text(_fmtDate(_dueDate)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'الإجمالي: ${total.toStringAsFixed(0)} ج.م  •  المتبقي: ${remaining.toStringAsFixed(0)} ج.م',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: remaining > 0 ? t.caution : t.success),
                ),
              ],
              const SizedBox(height: 10),
              PaymentMethodSelector(
                value: _paymentMethod,
                onChanged: (v) => setState(() => _paymentMethod = v),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: _checkInImmediately,
                onChanged: (v) => setState(() => _checkInImmediately = v ?? false),
                title: const Text('تسجيل دخول فوري بعد الحفظ', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات (اختياري)'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: t.danger, fontWeight: FontWeight.w700, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _submitting ? null : () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: Text(_submitting ? 'جاري الحفظ...' : 'تفعيل الاشتراك'),
        ),
      ],
    );
  }
}

Future<bool> showCollectBalanceModal(
  BuildContext context,
  WidgetRef ref, {
  required String membershipUuid,
  required String memberName,
  required String memberCode,
  required double remainingAmount,
}) async {
  final amtCtrl = TextEditingController(text: remainingAmount.toStringAsFixed(0));
  var paymentMethod = 1;
  String? error;

  final result = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('تحصيل متبقي / قسط', style: TextStyle(fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('العضو: $memberName ($memberCode)', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('المتبقي الحالي: ${remainingAmount.toStringAsFixed(0)} ج.م', style: TextStyle(color: ctx.tokens.caution, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'المبلغ المحصّل الآن (ج.م)'),
              ),
              const SizedBox(height: 12),
              PaymentMethodSelector(
                value: paymentMethod,
                onChanged: (v) => setLocal(() => paymentMethod = v),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: TextStyle(color: ctx.tokens.danger, fontWeight: FontWeight.w700, fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final amt = double.tryParse(amtCtrl.text) ?? 0;
              if (amt <= 0 || amt > remainingAmount + 0.01) {
                setLocal(() => error = 'يرجى إدخال مبلغ صحيح بحد أقصى ${remainingAmount.toStringAsFixed(0)} ج.م');
                return;
              }
              try {
                final res = await ref.read(gymRepositoryProvider).collectBalance(
                      membershipUuid: membershipUuid,
                      amount: amt,
                      paymentMethod: paymentMethod,
                    );
                if (ctx.mounted) Navigator.pop(ctx, res);
              } catch (e) {
                setLocal(() => error = e.toString().replaceFirst('Exception: ', ''));
              }
            },
            child: const Text('تحصيل وتسجيل الخزنة'),
          ),
        ],
      ),
    ),
  );

  if (result == null || !context.mounted) return false;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('تم تحصيل ${(result['collected'] as num).toStringAsFixed(0)} ج.م بنجاح ✅')),
  );
  return true;
}
