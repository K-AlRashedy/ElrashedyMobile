import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/numeric_keypad_sheet.dart';

class ExecutiveAccountsTab extends StatefulWidget {
  final ApiClient api;
  final VoidCallback? onSafeChanged;

  const ExecutiveAccountsTab({
    super.key,
    required this.api,
    this.onSafeChanged,
  });

  @override
  State<ExecutiveAccountsTab> createState() => ExecutiveAccountsTabState();
}

class ExecutiveAccountsTabState extends State<ExecutiveAccountsTab> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _transactions = [];
  List<Map<String, dynamic>> _owners = [];
  List<Map<String, dynamic>> _ownerTotals = [];
  String _netOut = '0.00';
  String _safeOut = '0.00';
  String _shiftOut = '0.00';
  String _hospitalityOut = '0.00';
  String _periodPreset = 'year';
  int? _selectedOwnerId;

  @override
  void initState() {
    super.initState();
    reload();
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return [];
  }

  Map<String, String> _dateParams() {
    final now = DateTime.now();
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (_periodPreset == 'today') {
      final s = fmt(now);
      return {'start_date': s, 'end_date': s};
    }
    if (_periodPreset == 'month') {
      return {'start_date': fmt(DateTime(now.year, now.month, 1)), 'end_date': fmt(now)};
    }
    if (_periodPreset == 'year') {
      return {'start_date': fmt(DateTime(now.year, 1, 1)), 'end_date': fmt(now)};
    }
    return {};
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final params = <String, dynamic>{
        'page_size': '100',
        ..._dateParams(),
        if (_selectedOwnerId != null) 'owner_id': '$_selectedOwnerId',
      };
      final res = await widget.api.get('/api/v1/treasury/executive-accounts/', queryParams: params);
      if (res is Map<String, dynamic> && mounted) {
        final summary = res['summary'] is Map ? res['summary'] as Map : const {};
        setState(() {
          _transactions = _mapList(res['results']);
          _owners = _mapList(res['owners']);
          _ownerTotals = _mapList(res['owner_totals']);
          _netOut = summary['net_out']?.toString() ?? '0.00';
          _safeOut = summary['safe_out']?.toString() ?? '0.00';
          _shiftOut = summary['shift_out']?.toString() ?? '0.00';
          _hospitalityOut = summary['hospitality_out']?.toString() ?? '0.00';
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> openCreateSheet() async {
    if (_owners.isEmpty) {
      await reload();
    }
    if (!mounted) return;
    if (_owners.isEmpty) {
      AppFeedback.showError(context, 'لا يوجد أعضاء إدارة عليا مضافين.');
      return;
    }

    int? ownerId = _selectedOwnerId ?? _owners.first['id'] as int?;
    String direction = 'out';
    String safeType = 'cash';
    final amountCtrl = TextEditingController();
    final dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().split('T').first);
    final notesCtrl = TextEditingController();
    bool submitting = false;
    String? formError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'تسجيل حركة إدارة عليا',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                    ],
                  ),
                  AppInlineError(message: formError),
                  DropdownButtonFormField<int>(
                    isExpanded: true,
                    value: _owners.any((o) => o['id'] == ownerId) ? ownerId : null,
                    decoration: const InputDecoration(labelText: 'عضو الإدارة العليا *', isDense: true),
                    items: _owners
                        .map((o) => DropdownMenuItem<int>(
                              value: o['id'] as int,
                              child: Text('${o['name']}', style: const TextStyle(fontFamily: 'Cairo')),
                            ))
                        .toList(),
                    onChanged: (v) => setSheetState(() => ownerId = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: direction,
                          decoration: const InputDecoration(labelText: 'نوع الحركة', isDense: true),
                          items: const [
                            DropdownMenuItem(value: 'out', child: Text('تحويل للإدارة العليا', style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5))),
                            DropdownMenuItem(value: 'in', child: Text('توريد للخزينة', style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5))),
                          ],
                          onChanged: (v) => setSheetState(() => direction = v ?? 'out'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          value: safeType,
                          decoration: const InputDecoration(labelText: 'الخزينة', isDense: true),
                          items: const [
                            DropdownMenuItem(value: 'cash', child: Text('نقدي', style: TextStyle(fontFamily: 'Cairo'))),
                            DropdownMenuItem(value: 'instapay', child: Text('InstaPay', style: TextStyle(fontFamily: 'Cairo'))),
                            DropdownMenuItem(value: 'wallet', child: Text('فودافون كاش', style: TextStyle(fontFamily: 'Cairo'))),
                            DropdownMenuItem(value: 'visa', child: Text('فيزا', style: TextStyle(fontFamily: 'Cairo'))),
                          ],
                          onChanged: (v) => setSheetState(() => safeType = v ?? 'cash'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: AppNumericField(
                          controller: amountCtrl,
                          label: 'المبلغ *',
                          unit: 'ج.م',
                          isDense: true,
                          quickAddValues: const [500, 1000, 5000],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: dateCtrl,
                          readOnly: true,
                          decoration: const InputDecoration(labelText: 'التاريخ', isDense: true),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: DateTime.tryParse(dateCtrl.text) ?? DateTime.now(),
                              firstDate: DateTime(2023),
                              lastDate: DateTime.now(),
                            );
                            if (picked != null) {
                              setSheetState(() => dateCtrl.text = picked.toIso8601String().split('T').first);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(labelText: 'ملاحظات', isDense: true),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                            if (ownerId == null || amt <= 0) {
                              setSheetState(() => formError = 'اختر العضو وأدخل مبلغاً أكبر من صفر.');
                              return;
                            }
                            setSheetState(() {
                              submitting = true;
                              formError = null;
                            });
                            try {
                              await widget.api.post('/api/v1/treasury/executive-accounts/create/', body: {
                                'owner_id': ownerId,
                                'direction': direction,
                                'safe_type': safeType,
                                'amount': amountCtrl.text.trim(),
                                'date': dateCtrl.text.trim(),
                                'notes': notesCtrl.text.trim(),
                              });
                              if (!mounted) return;
                              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                              AppFeedback.showSuccess(context, 'تم تسجيل الحركة بنجاح');
                              widget.onSafeChanged?.call();
                              await reload();
                            } catch (e) {
                              if (ctx.mounted) {
                                setSheetState(() {
                                  submitting = false;
                                  formError = e.toString();
                                });
                              }
                            }
                          },
                    child: submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('حفظ واعتماد'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    amountCtrl.dispose();
    dateCtrl.dispose();
    notesCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final chip in const [
                      ('year', 'هذا العام'),
                      ('month', 'هذا الشهر'),
                      ('today', 'اليوم'),
                      ('all', 'الكل'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(chip.$2, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, fontWeight: FontWeight.bold)),
                          selected: _periodPreset == chip.$1,
                          onSelected: (_) {
                            setState(() => _periodPreset = chip.$1);
                            reload();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('صافي تحويلات الإدارة العليا', style: TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                        Text('خزينة: $_safeOut • ورديات: $_shiftOut • ضيافة: $_hospitalityOut', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textSecondary)),
                      ],
                    ),
                    Text('$_netOut ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                  ],
                ),
              ),
              if (_owners.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<int?>(
                  isExpanded: true,
                  value: _owners.any((o) => o['id'] == _selectedOwnerId) ? _selectedOwnerId : null,
                  decoration: const InputDecoration(labelText: 'تصفية حسب العضو', isDense: true),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('جميع الأعضاء', style: TextStyle(fontFamily: 'Cairo'))),
                    ..._owners.map((o) => DropdownMenuItem<int?>(value: o['id'] as int, child: Text('${o['name']}', style: const TextStyle(fontFamily: 'Cairo')))),
                  ],
                  onChanged: (v) {
                    setState(() => _selectedOwnerId = v);
                    reload();
                  },
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const AppLoadingView(message: 'جاري تحميل حسابات الإدارة العليا...')
              : _error != null
                  ? AppErrorView(message: _error!, onRetry: reload)
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                        children: [
                          if (_ownerTotals.isNotEmpty) ...[
                            const Text('ملخص الأعضاء:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                            const SizedBox(height: 8),
                            ..._ownerTotals.map((row) => Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text('${row['owner_name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                                            Text(
                                              'خزينة: ${row['safe_out']} • ورديات: ${row['shift_out']} • ضيافة: ${row['hospitality_out'] ?? '0.00'} • توريد: ${row['total_in']}',
                                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textSecondary),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Text('${row['net_out']} ج.م',
                                          style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.primary)),
                                    ],
                                  ),
                                )),
                            const SizedBox(height: 8),
                          ],
                          const Text('سجل الحركات:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                          const SizedBox(height: 8),
                          if (_transactions.isEmpty)
                            const AppEmptyView(title: 'لا توجد حركات مسجلة في هذه الفترة')
                          else
                            ..._transactions.map((tx) {
                              final isOut = tx['direction'] == 'out';
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(13),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${tx['owner_name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                                          Text(
                                            '${tx['date'] ?? ''} • ${tx['source'] == 'hospitality' ? "ضيافة POS #${tx['sale_id'] ?? tx['pos_ticket_id'] ?? ''} (${tx['branch_name']})" : tx['source'] == 'shift' ? "وردية #${tx['cash_in_id']} (${tx['branch_name']})" : "خزينة: ${tx['safe_label']}"}',
                                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary),
                                          ),
                                          if ((tx['notes']?.toString() ?? '').isNotEmpty)
                                            Text('${tx['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                                        ],
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text('${tx['amount']} ج.م',
                                            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14, color: isOut ? AppColors.textPrimary : AppColors.success)),
                                        AppStatusBadge(label: isOut ? 'تحويل' : 'توريد', color: isOut ? AppColors.warning : AppColors.success),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),
        ),
      ],
    );
  }
}
