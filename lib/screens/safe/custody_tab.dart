import 'package:flutter/material.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/numeric_keypad_sheet.dart';

typedef CustodyOptionPicker = Future<int?> Function(
  BuildContext ctx, {
  required String title,
  required List<Map<String, dynamic>> items,
  required String Function(Map<String, dynamic>) labelOf,
  String Function(Map<String, dynamic>)? subtitleOf,
  int? selectedId,
});

class CustodyTab extends StatefulWidget {
  final ApiClient api;
  final List<Map<String, dynamic>> employees;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> suppliers;
  final List<Map<String, dynamic>> branches;
  final CustodyOptionPicker pickOption;
  final Future<void> Function() onEnsureOptions;
  final VoidCallback? onSafeChanged;

  const CustodyTab({
    super.key,
    required this.api,
    required this.employees,
    required this.accounts,
    required this.suppliers,
    required this.branches,
    required this.pickOption,
    required this.onEnsureOptions,
    this.onSafeChanged,
  });

  @override
  State<CustodyTab> createState() => CustodyTabState();
}

class CustodyTabState extends State<CustodyTab> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _entries = [];
  List<Map<String, dynamic>> _openBalances = [];
  List<Map<String, dynamic>> _pendingClaims = [];
  String _totalOpen = '0.00';
  int _openHoldersCount = 0;
  String _entryTypeFilter = '';
  int? _employeeFilterId;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return [];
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
        if (_entryTypeFilter.isNotEmpty) 'entry_type': _entryTypeFilter,
        if (_employeeFilterId != null) 'employee_id': '$_employeeFilterId',
        if (_searchCtrl.text.trim().isNotEmpty) 'q': _searchCtrl.text.trim(),
      };
      final res = await widget.api.get('/api/v1/treasury/custody/', queryParams: params);
      if (res is Map<String, dynamic> && mounted) {
        final summary = res['summary'] is Map ? res['summary'] as Map : const {};
        setState(() {
          _entries = _mapList(res['results']);
          _openBalances = _mapList(res['open_balances']);
          _pendingClaims = _mapList(res['pending_claims']);
          _totalOpen = summary['total_open_custody']?.toString() ?? '0.00';
          _openHoldersCount = (summary['open_holders_count'] as int?) ?? _openBalances.length;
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

  Future<void> openIssueSheet({int? preselectedEmployeeId}) async {
    await widget.onEnsureOptions();
    if (!mounted) return;
    if (widget.employees.isEmpty) {
      AppFeedback.showError(context, 'لا يوجد موظفون متاحون.');
      return;
    }

    int? selectedEmpId = preselectedEmployeeId ?? widget.employees.first['id'] as int?;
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
        builder: (ctx, setSheetState) {
          final emp = widget.employees.where((e) => e['id'] == selectedEmpId).firstOrNull;
          return Padding(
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
                            'صرف / تغذية عهدة موظف',
                            style: TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                      ],
                    ),
                    AppInlineError(message: formError),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        final picked = await widget.pickOption(
                          ctx,
                          title: 'اختر الموظف',
                          items: widget.employees,
                          labelOf: (e) => '${e['name'] ?? ''}',
                          subtitleOf: (e) => '${e['branch_name'] ?? ''}',
                          selectedId: selectedEmpId,
                        );
                        if (picked != null && ctx.mounted) setSheetState(() => selectedEmpId = picked);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'الموظف *',
                          isDense: true,
                          suffixIcon: Icon(Icons.search_rounded, size: 20),
                        ),
                        child: Text(
                          emp?['name']?.toString() ?? 'اختر الموظف...',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            value: safeType,
                            decoration: const InputDecoration(labelText: 'الخزينة *', isDense: true),
                            items: const [
                              DropdownMenuItem(value: 'cash', child: Text('نقدي (Cash)', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'instapay', child: Text('InstaPay', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'wallet', child: Text('فودافون كاش', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'visa', child: Text('فيزا (VISA)', style: TextStyle(fontFamily: 'Cairo'))),
                            ],
                            onChanged: (v) => setSheetState(() => safeType = v ?? 'cash'),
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
                    AppNumericField(
                      controller: amountCtrl,
                      label: 'مبلغ العهدة *',
                      unit: 'ج.م',
                      quickAddValues: const [200, 500, 1000, 2000],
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
                              if (selectedEmpId == null || amt <= 0) {
                                setSheetState(() => formError = 'اختر الموظف وأدخل مبلغاً أكبر من صفر.');
                                return;
                              }
                              setSheetState(() {
                                submitting = true;
                                formError = null;
                              });
                              try {
                                await widget.api.post('/api/v1/treasury/custody/issue/', body: {
                                  'employee_id': selectedEmpId,
                                  'safe_type': safeType,
                                  'amount': amountCtrl.text.trim(),
                                  'date': dateCtrl.text.trim(),
                                  'notes': notesCtrl.text.trim(),
                                });
                                if (!mounted) return;
                                if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                AppFeedback.showSuccess(context, 'تم صرف العهدة بنجاح');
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
                          : const Text('اعتماد وصرف العهدة'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
    dateCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> openSettleSheet({int? preselectedEmployeeId}) async {
    await widget.onEnsureOptions();
    if (!mounted) return;
    if (_openBalances.isEmpty) {
      AppFeedback.showError(context, 'لا توجد عهد مفتوحة للتسوية حالياً.');
      return;
    }

    int? selectedEmpId = preselectedEmployeeId ?? _openBalances.first['employee_id'] as int?;
    final dateCtrl = TextEditingController(text: DateTime.now().toIso8601String().split('T').first);
    final returnAmtCtrl = TextEditingController();
    final returnNotesCtrl = TextEditingController();
    String returnSafe = 'cash';
    final expenseRows = <Map<String, dynamic>>[];
    final supplierRows = <Map<String, dynamic>>[];
    final selectedClaims = <int>{};
    bool submitting = false;
    String? formError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final holder = _openBalances.where((b) => b['employee_id'] == selectedEmpId).firstOrNull;
          final openBal = double.tryParse(holder?['balance']?.toString() ?? '0') ?? 0;
          final expTotal = expenseRows.fold<double>(0, (s, r) => s + (double.tryParse('${r['amount']}') ?? 0));
          final supTotal = supplierRows.fold<double>(0, (s, r) => s + (double.tryParse('${r['amount']}') ?? 0));
          final retTotal = double.tryParse(returnAmtCtrl.text.trim()) ?? 0;
          final holderClaims = _pendingClaims.where((c) => c['employee_id'] == selectedEmpId).toList();
          final claimTotal = holderClaims.where((c) => selectedClaims.contains(c['id'])).fold<double>(0, (sum, c) => sum + (double.tryParse(c['amount'].toString()) ?? 0));
          final settleTotal = expTotal + supTotal + retTotal + claimTotal;
          final remaining = openBal - settleTotal;
          final overLimit = settleTotal > openBal + 0.001;

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.92),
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
                            'تسوية / تصفية عهدة موظف',
                            style: TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                      ],
                    ),
                    AppInlineError(message: formError),
                    DropdownButtonFormField<int>(
                      isExpanded: true,
                      value: _openBalances.any((b) => b['employee_id'] == selectedEmpId) ? selectedEmpId : null,
                      decoration: const InputDecoration(labelText: 'حامل العهدة *', isDense: true),
                      items: _openBalances
                          .map((b) => DropdownMenuItem<int>(
                                value: b['employee_id'] as int,
                                child: Text(
                                  '${b['employee_name']} (رصيد: ${b['balance']} ج.م)',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 13),
                                ),
                              ))
                          .toList(),
                      onChanged: (v) => setSheetState(() { selectedEmpId = v; selectedClaims.clear(); }),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: dateCtrl,
                      readOnly: true,
                      decoration: const InputDecoration(labelText: 'تاريخ التسوية', isDense: true),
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
                    const SizedBox(height: 12),
                    if (holderClaims.isNotEmpty) ...[
                      const Text('مصروفات الموظف بانتظار المراجعة', style: TextStyle(fontWeight: FontWeight.bold)),
                      ...holderClaims.map((claim) => CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: selectedClaims.contains(claim['id']),
                        title: Text(claim['account_name'].toString() + ' • ' + claim['amount'].toString() + ' ج.م'),
                        subtitle: Text([claim['branch_name'], claim['expense_date'], claim['reason']].join(' • ')),
                        secondary: IconButton(
                          tooltip: 'رفض الطلب', icon: const Icon(Icons.close_rounded),
                          onPressed: submitting ? null : () async {
                            final note = TextEditingController();
                            final confirmed = await showDialog<bool>(context: ctx, builder: (dialog) => AlertDialog(
                              title: const Text('رفض المصروف'),
                              content: TextField(controller: note, maxLength: 255, decoration: const InputDecoration(labelText: 'سبب الرفض')),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('رجوع')),
                                FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('رفض')),
                              ],
                            ));
                            final reason = note.text.trim();
                            note.dispose();
                            if (confirmed != true || !ctx.mounted) return;
                            if (reason.isEmpty) {
                              setSheetState(() => formError = 'أدخل سبب الرفض.');
                              return;
                            }
                            try {
                              await widget.api.post('/api/v1/treasury/custody/claims/' + claim['id'].toString() + '/reject/', body: {'note': reason});
                              if (!ctx.mounted) return;
                              setSheetState(() {
                                selectedClaims.remove(claim['id']);
                                _pendingClaims.removeWhere((c) => c['id'] == claim['id']);
                                formError = null;
                              });
                            } catch (e) {
                              if (ctx.mounted) setSheetState(() => formError = e.toString());
                            }
                          },
                        ),
                        onChanged: submitting ? null : (v) => setSheetState(() {
                          if (v == true) { selectedClaims.add(claim['id'] as int); }
                          else { selectedClaims.remove(claim['id']); }
                        }),
                      )),
                      const Divider(),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Text('مصروفات الشركة (${expenseRows.length})',
                              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        if (widget.accounts.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('إضافة مصروف', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                            onPressed: () async {
                              final row = await _pickExpenseRow(ctx);
                              if (row != null) setSheetState(() => expenseRows.add(row));
                            },
                          ),
                      ],
                    ),
                    ...expenseRows.asMap().entries.map((entry) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${entry.value['account_name']} — ${entry.value['amount']} ج.م',
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            [entry.value['branch_name'] ?? '', entry.value['reason'] ?? ''].where((s) => s.toString().isNotEmpty).join(' • '),
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 11),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                            onPressed: () => setSheetState(() => expenseRows.removeAt(entry.key)),
                          ),
                        )),
                    const Divider(),
                    Row(
                      children: [
                        Expanded(
                          child: Text('سدادات الموردين (${supplierRows.length})',
                              style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        if (widget.suppliers.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('إضافة مورد', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                            onPressed: () async {
                              final row = await _pickSupplierRow(ctx);
                              if (row != null) setSheetState(() => supplierRows.add(row));
                            },
                          ),
                      ],
                    ),
                    ...supplierRows.asMap().entries.map((entry) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${entry.value['supplier_name']} — ${entry.value['amount']} ج.م',
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                          subtitle: (entry.value['notes']?.toString() ?? '').isNotEmpty
                              ? Text('${entry.value['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                              : null,
                          trailing: IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                            onPressed: () => setSheetState(() => supplierRows.removeAt(entry.key)),
                          ),
                        )),
                    const Divider(),
                    const Text('رد فائض نقدي للخزينة (اختياري):',
                        style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12.5)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: AppNumericField(
                            controller: returnAmtCtrl,
                            label: 'مبلغ المرتجع',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            value: returnSafe,
                            decoration: const InputDecoration(labelText: 'الخزينة المستلمة', isDense: true),
                            items: const [
                              DropdownMenuItem(value: 'cash', child: Text('نقدي', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'instapay', child: Text('InstaPay', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'wallet', child: Text('فودافون كاش', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'visa', child: Text('فيزا', style: TextStyle(fontFamily: 'Cairo'))),
                            ],
                            onChanged: (v) => setSheetState(() => returnSafe = v ?? 'cash'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: returnNotesCtrl,
                      decoration: const InputDecoration(labelText: 'ملاحظات رد الفائض', isDense: true),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: overLimit ? AppColors.dangerSoft : AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'التسوية: ${settleTotal.toStringAsFixed(2)} ج.م',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: overLimit ? AppColors.error : AppColors.primaryDark,
                            ),
                          ),
                          Text(
                            'المتبقي: ${remaining.toStringAsFixed(2)} ج.م',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: overLimit ? AppColors.error : AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: submitting || selectedEmpId == null || settleTotal <= 0 || overLimit
                          ? null
                          : () async {
                              setSheetState(() {
                                submitting = true;
                                formError = null;
                              });
                              try {
                                await widget.api.post('/api/v1/treasury/custody/settle/', body: {
                                  'employee_id': selectedEmpId,
                                  'expense_claim_ids': selectedClaims.toList(),
                                  'date': dateCtrl.text.trim(),
                                  'expenses': expenseRows
                                      .map((e) => {
                                            'account_id': e['account_id'],
                                            'beneficiary_branch_id': e['beneficiary_branch_id'],
                                            'amount': e['amount'],
                                            'reason': e['reason'] ?? '',
                                          })
                                      .toList(),
                                  'supplier_payments': supplierRows
                                      .map((s) => {
                                            'supplier_id': s['supplier_id'],
                                            'amount': s['amount'],
                                            'notes': s['notes'] ?? '',
                                          })
                                      .toList(),
                                  'return_amount': returnAmtCtrl.text.trim().isEmpty ? '0' : returnAmtCtrl.text.trim(),
                                  'return_safe_type': returnSafe,
                                  'return_notes': returnNotesCtrl.text.trim(),
                                });
                                if (!mounted) return;
                                if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                AppFeedback.showSuccess(context, 'تمت تسوية العهدة بنجاح');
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
                          : const Text('اعتماد التسوية'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    dateCtrl.dispose();
    returnAmtCtrl.dispose();
    returnNotesCtrl.dispose();
  }

  Future<Map<String, dynamic>?> _pickExpenseRow(BuildContext ctx) async {
    int? accId = widget.accounts.first['id'] as int?;
    int? branchId = widget.branches.isNotEmpty ? widget.branches.first['id'] as int? : null;
    final amtCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final res = await showDialog<Map<String, dynamic>>(
      context: ctx,
      builder: (dCtx) => StatefulBuilder(
        builder: (context, setDState) {
          final acc = widget.accounts.where((a) => a['id'] == accId).firstOrNull;
          final br = widget.branches.where((b) => b['id'] == branchId).firstOrNull;
          return AlertDialog(
            title: const Text('إضافة مصروف من العهدة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () async {
                      final picked = await widget.pickOption(
                        context,
                        title: 'اختر بند المصروف',
                        items: widget.accounts,
                        labelOf: (a) => '${a['name'] ?? ''}',
                        selectedId: accId,
                      );
                      if (picked != null && context.mounted) setDState(() => accId = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'بند المصروف *', isDense: true, suffixIcon: Icon(Icons.search_rounded, size: 18)),
                      child: Text(acc?['name']?.toString() ?? 'اختر البند...', style: const TextStyle(fontFamily: 'Cairo', fontSize: 13)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (widget.branches.isNotEmpty)
                    InkWell(
                      onTap: () async {
                        final picked = await widget.pickOption(
                          context,
                          title: 'اختر الفرع المستفيد',
                          items: widget.branches,
                          labelOf: (b) => '${b['name'] ?? ''}',
                          selectedId: branchId,
                        );
                        if (picked != null && context.mounted) setDState(() => branchId = picked);
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(labelText: 'الفرع المستفيد', isDense: true, suffixIcon: Icon(Icons.search_rounded, size: 18)),
                        child: Text(br?['name']?.toString() ?? 'اختر الفرع...', style: const TextStyle(fontFamily: 'Cairo', fontSize: 13)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  AppNumericField(controller: amtCtrl, label: 'المبلغ *', unit: 'ج.م', quickAddValues: const [50, 100, 200]),
                  const SizedBox(height: 10),
                  TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'البيان / السبب', isDense: true)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                  if (accId == null || amt <= 0) return;
                  Navigator.pop(dCtx, {
                    'account_id': accId,
                    'account_name': acc?['name'] ?? '',
                    'beneficiary_branch_id': branchId,
                    'branch_name': br?['name'] ?? '',
                    'amount': amtCtrl.text.trim(),
                    'reason': reasonCtrl.text.trim(),
                  });
                },
                child: const Text('إضافة'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    reasonCtrl.dispose();
    return res;
  }

  Future<Map<String, dynamic>?> _pickSupplierRow(BuildContext ctx) async {
    int? supId = widget.suppliers.first['id'] as int?;
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final res = await showDialog<Map<String, dynamic>>(
      context: ctx,
      builder: (dCtx) => StatefulBuilder(
        builder: (context, setDState) {
          final sup = widget.suppliers.where((s) => s['id'] == supId).firstOrNull;
          return AlertDialog(
            title: const Text('إضافة سداد مورد من العهدة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    onTap: () async {
                      final picked = await widget.pickOption(
                        context,
                        title: 'اختر المورد',
                        items: widget.suppliers,
                        labelOf: (s) => '${s['name'] ?? ''}',
                        selectedId: supId,
                      );
                      if (picked != null && context.mounted) setDState(() => supId = picked);
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'المورد *', isDense: true, suffixIcon: Icon(Icons.search_rounded, size: 18)),
                      child: Text(sup?['name']?.toString() ?? 'اختر المورد...', style: const TextStyle(fontFamily: 'Cairo', fontSize: 13)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  AppNumericField(controller: amtCtrl, label: 'المبلغ المسدد *', unit: 'ج.م', quickAddValues: const [100, 200, 500, 1000]),
                  const SizedBox(height: 10),
                  TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات', isDense: true)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                  if (supId == null || amt <= 0) return;
                  Navigator.pop(dCtx, {
                    'supplier_id': supId,
                    'supplier_name': sup?['name'] ?? '',
                    'amount': amtCtrl.text.trim(),
                    'notes': notesCtrl.text.trim(),
                  });
                },
                child: const Text('إضافة'),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    notesCtrl.dispose();
    return res;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('العهد المفتوحة ($_openHoldersCount)',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                    Text('$_totalOpen ج.م',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.primary)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.add_card_rounded, size: 18),
                      label: const Text('صرف عهدة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12.5)),
                      onPressed: () => openIssueSheet(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.fact_check_rounded, size: 18),
                      label: const Text('تسوية عهدة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12.5)),
                      onPressed: () => openSettleSheet(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final chip in const [
                      ('', 'الكل'),
                      ('issue', 'صرف'),
                      ('settle_expense', 'مصروفات'),
                      ('settle_supplier', 'موردين'),
                      ('return_cash', 'مرتجع'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(chip.$2, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, fontWeight: FontWeight.bold)),
                          selected: _entryTypeFilter == chip.$1,
                          onSelected: (_) {
                            setState(() => _entryTypeFilter = chip.$1);
                            reload();
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const AppLoadingView(message: 'جاري تحميل العهد...')
              : _error != null
                  ? AppErrorView(message: _error!, onRetry: reload)
                  : RefreshIndicator(
                      onRefresh: reload,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                        children: [
                          if (_openBalances.isNotEmpty) ...[
                            const Text('حاملو العهد المفتوحة:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                            const SizedBox(height: 8),
                            ..._openBalances.map((b) => Container(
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
                                            Text('${b['employee_name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                                            Text('${b['branch_name'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary)),
                                          ],
                                        ),
                                      ),
                                      Text('${b['balance']} ج.م',
                                          style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.warning)),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () => openSettleSheet(preselectedEmployeeId: b['employee_id'] as int?),
                                        child: const Text('تسوية', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12)),
                                      ),
                                    ],
                                  ),
                                )),
                            const SizedBox(height: 8),
                          ],
                          const Text('سجل حركات العهد:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                          const SizedBox(height: 8),
                          if (_entries.isEmpty)
                            const AppEmptyView(title: 'لا توجد حركات عهد مسجلة')
                          else
                            ..._entries.map((e) {
                              final isIssue = e['entry_type'] == 'issue';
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
                                          Text('${e['employee_name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                                          Text(
                                            '${e['date'] ?? ''} • ${e['entry_type_display'] ?? ''}${(e['detail_label']?.toString() ?? '').isNotEmpty ? " • ${e['detail_label']}" : ""}',
                                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary),
                                          ),
                                          if ((e['notes']?.toString() ?? '').isNotEmpty)
                                            Text('${e['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${e['amount']} ج.م',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: isIssue ? AppColors.primary : AppColors.success,
                                      ),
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
