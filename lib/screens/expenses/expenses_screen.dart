import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/numeric_keypad_sheet.dart';

class ExpensesScreen extends StatefulWidget {
  final bool openCreate;

  const ExpensesScreen({super.key, this.openCreate = false});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final _uuid = const Uuid();
  Timer? _debounce;
  ApiCancelToken? _cancelToken;

  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _expenses = [];
  List<Map<String, dynamic>> _accounts = [];

  int? _selectedBranchId;
  int? _selectedAccountId;
  DateTimeRange? _customRange;
  String _canceledFilter = 'active'; // active | canceled | all
  String _datePreset = 'all'; // all | today | yesterday | month
  String _summaryTotal = '0.00';
  int _summaryCount = 0;

  ApiClient get _api => context.read<ApiClient>();

  String _normalizeArabic(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064b-\u065f\u0670]'), '')
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
  }

  Map<String, String> _dateParams() {
    final nowDt = DateTime.now();
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (_datePreset == 'custom' && _customRange != null) {
      return {'start_date': fmt(_customRange!.start), 'end_date': fmt(_customRange!.end)};
    }
    if (_datePreset == 'today') {
      final s = fmt(nowDt);
      return {'start_date': s, 'end_date': s};
    }
    if (_datePreset == 'yesterday') {
      final y = nowDt.subtract(const Duration(days: 1));
      final s = fmt(y);
      return {'start_date': s, 'end_date': s};
    }
    if (_datePreset == 'month') {
      final first = DateTime(nowDt.year, nowDt.month, 1);
      return {'start_date': fmt(first), 'end_date': fmt(nowDt)};
    }
    return {};
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.wait([_loadOptions(), _loadExpenses()]);
      if (widget.openCreate && mounted) _showExpenseFormSheet();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final loaded = <Map<String, dynamic>>[];
      int page = 1;
      bool hasNext = true;
      while (hasNext && page <= 5) {
        final res = await _api.get('/api/v1/expenses/options/', queryParams: {'page': page, 'page_size': '100'});
        if (res is! Map<String, dynamic>) break;
        final raw = res['results'] as List<dynamic>? ?? res['accounts'] as List<dynamic>? ?? [];
        loaded.addAll(raw.whereType<Map<String, dynamic>>());
        hasNext = res['has_next'] == true;
        page++;
      }
      if (mounted) setState(() => _accounts = loaded);
    } catch (_) {}
  }

  Future<void> _loadExpenses() async {
    _cancelToken?.cancel();
    final token = ApiCancelToken();
    _cancelToken = token;

    setState(() { _isLoading = true; _error = null; });
    try {
      final params = <String, dynamic>{
        'page_size': '100',
        ..._dateParams(),
        if (_selectedBranchId != null) 'beneficiary_branch_id': _selectedBranchId.toString(),
        if (_selectedAccountId != null) 'account_id': _selectedAccountId.toString(),
        if (_canceledFilter == 'active') 'is_canceled': 'false',
        if (_canceledFilter == 'canceled') 'is_canceled': 'true',
        if (_searchCtrl.text.trim().isNotEmpty) 'q': _searchCtrl.text.trim(),
      };
      final res = await _api.get('/api/v1/expenses/', queryParams: params, cancelToken: token);
      if (res is Map<String, dynamic> && mounted) {
        final raw = res['results'] as List<dynamic>? ?? res['expenses'] as List<dynamic>? ?? [];
        final list = raw.whereType<Map<String, dynamic>>().toList();
        final summary = res['summary'] is Map ? res['summary'] as Map : null;
        final fallbackSum = list.fold<double>(
          0,
          (acc, e) => acc + (e['is_canceled'] == true ? 0 : (double.tryParse('${e['amount'] ?? 0}') ?? 0)),
        );
        setState(() {
          _expenses = list;
          _summaryTotal = summary?['total_amount']?.toString() ?? fallbackSum.toStringAsFixed(2);
          _summaryCount = (summary?['count'] as int?) ?? list.length;
          _isLoading = false;
        });
      }
    } on ApiException catch (e) {
      if (e.message == 'تم إلغاء الطلب.') return;
      if (mounted) setState(() { _isLoading = false; _error = e.message; });
    } catch (e) {
      if (mounted) setState(() { _isLoading = false; _error = e.toString(); });
    }
  }

  Future<void> _toggleCancelRestore(Map<String, dynamic> exp) async {
    final isCanceled = exp['is_canceled'] == true;
    final id = exp['id'] as int;
    final confirmed = await AppConfirmDialog.show(
      context,
      title: isCanceled ? 'استعادة المصروف؟' : 'إلغاء المصروف؟',
      message: isCanceled
          ? 'سيتم إعادة تفعيل المصروف وخصم قيمته من الخزينة أو الوردية.'
          : 'سيتم إلغاء المصروف ورد قيمته إلى الخزينة أو الوردية.',
      confirmLabel: isCanceled ? 'استعادة' : 'إلغاء المصروف',
      isDestructive: !isCanceled,
    );
    if (!confirmed) return;

    try {
      if (isCanceled) {
        await _api.post('/api/v1/expenses/$id/restore/', idempotencyKey: _uuid.v4(), body: const {});
      } else {
        await _api.post('/api/v1/expenses/$id/cancel/', idempotencyKey: _uuid.v4(), body: const {});
      }
      if (!mounted) return;
      AppFeedback.showSuccess(
        context,
        isCanceled ? 'تم استعادة المصروف بنجاح' : 'تم إلغاء المصروف ورد المبلغ للخزينة',
      );
      await _loadExpenses();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _deleteExpense(Map<String, dynamic> exp) async {
    final id = exp['id'] as int;
    final accName = (exp['account'] as Map<String, dynamic>?)?['name']?.toString() ?? 'مصروف';
    final amount = exp['amount']?.toString() ?? '0.00';
    final isStandalone = exp['is_standalone'] == true;
    final shiftDone = !isStandalone && (exp['shift']?['is_done'] == true);
    final reversalHint = isStandalone
        ? 'سيتم حذف المصروف #$id ($accName) بقيمة $amount ج.م ورد المبلغ لرصيد الخزينة تلقائياً.'
        : shiftDone
            ? 'سيتم حذف مصروف الوردية المعتمدة #$id ($accName) بقيمة $amount ج.م ورد المبلغ لرصيد الخزينة النقدية.'
            : 'سيتم حذف مصروف الوردية المعلقة #$id ($accName) بقيمة $amount ج.م ورده إلى درج الوردية.';
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'حذف المصروف نهائياً؟',
      message: reversalHint,
      confirmLabel: 'نعم، احذف وعُد للرصيد',
      isDestructive: true,
    );
    if (!confirmed) return;

    try {
      final res = await _api.post('/api/v1/expenses/$id/delete/', idempotencyKey: _uuid.v4(), body: const {});
      if (!mounted) return;
      final msg = (res is Map<String, dynamic> && res['message'] != null)
          ? res['message'].toString()
          : 'تم حذف المصروف وعكس أثره على الرصيد بنجاح';
      AppFeedback.showSuccess(context, msg);
      await _loadExpenses();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<int?> _pickAccountOption(
    BuildContext ctx, {
    required List<Map<String, dynamic>> items,
    required int? selectedId,
  }) {
    return showModalBottomSheet<int>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _ExpenseAccountPickerSheet(
        items: items,
        selectedId: selectedId,
        normalize: _normalizeArabic,
      ),
    );
  }

  Future<void> _showExpenseFormSheet({Map<String, dynamic>? existing}) async {
    if (_accounts.isEmpty) await _loadOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    final auth = context.read<AuthProvider>();
    final branches = (auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches)
        .map((b) => {'id': b.id, 'name': b.name})
        .toList();

    final accountOptions = List<Map<String, dynamic>>.from(_accounts);
    int? selectedAccountId = isEdit
        ? (existing['account_id'] as int? ?? (existing['account'] as Map<String, dynamic>?)?['id'] as int?)
        : (accountOptions.isNotEmpty ? accountOptions.first['id'] as int? : null);
    if (isEdit && selectedAccountId != null && !accountOptions.any((a) => a['id'] == selectedAccountId)) {
      final accObj = existing['account'] as Map<String, dynamic>?;
      accountOptions.add({'id': selectedAccountId, 'name': accObj?['name'] ?? 'حساب #$selectedAccountId'});
    }

    int? selectedBranchId = isEdit
        ? (existing['beneficiary_branch_id'] as int? ?? (existing['beneficiary_branch'] as Map<String, dynamic>?)?['id'] as int?)
        : (branches.isNotEmpty ? branches.first['id'] as int? : null);
    if (isEdit && selectedBranchId != null && !branches.any((b) => b['id'] == selectedBranchId)) {
      final brObj = existing['beneficiary_branch'] as Map<String, dynamic>?;
      branches.add({'id': selectedBranchId, 'name': brObj?['name'] ?? 'فرع #$selectedBranchId'});
    }

    final amountController = TextEditingController(text: isEdit ? (existing['amount'] ?? '').toString() : '');
    final reasonController = TextEditingController(text: existing?['reason']?.toString() ?? '');
    bool isSubmitting = false;
    String? formError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(left: 20, right: 20, top: 20, bottom: MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isEdit ? 'تعديل حساب ومركز تكلفة المصروف' : 'تسجيل مصروف مباشر من الخزينة',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 10),
                AppInlineError(message: formError),
                Builder(builder: (_) {
                  final chosenAcc = accountOptions.where((a) => a['id'] == selectedAccountId).firstOrNull;
                  final accTitle = chosenAcc?['name']?.toString() ?? 'اختر بند المصروف...';
                  final accParent = chosenAcc?['parent_name']?.toString() ?? '';
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () async {
                      final picked = await _pickAccountOption(
                        ctx,
                        items: accountOptions,
                        selectedId: selectedAccountId,
                      );
                      if (picked != null && ctx.mounted) {
                        setSheetState(() => selectedAccountId = picked);
                      }
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'بند المصروف (الحساب) *',
                        isDense: true,
                        suffixIcon: Icon(Icons.search_rounded, size: 20),
                      ),
                      child: Text(
                        accParent.isNotEmpty ? '$accTitle — $accParent' : accTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 13.5,
                          color: chosenAcc == null ? AppColors.textSecondary : AppColors.textPrimary,
                          fontWeight: chosenAcc == null ? FontWeight.normal : FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'الفرع المستفيد (مركز التكلفة) *'),
                  value: branches.any((b) => b['id'] == selectedBranchId) ? selectedBranchId : null,
                  items: branches
                      .map((b) => DropdownMenuItem<int>(value: b['id'] as int, child: Text(b['name']?.toString() ?? '', style: const TextStyle(fontFamily: 'Cairo'))))
                      .toList(),
                  onChanged: (val) => setSheetState(() => selectedBranchId = val),
                ),
                if (!isEdit) ...[
                  const SizedBox(height: 12),
                  AppNumericField(
                    controller: amountController,
                    label: 'المبلغ *',
                    unit: 'ج.م',
                    prefixIcon: Icons.payments_outlined,
                    quickAddValues: const [50, 100, 200, 500],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonController,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'بيان / سبب الصرف', prefixIcon: Icon(Icons.notes_rounded)),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final amt = double.tryParse(amountController.text.trim()) ?? 0;
                          if (selectedAccountId == null || selectedBranchId == null || (!isEdit && amt <= 0)) {
                            setSheetState(() => formError = 'يرجى اختيار الحساب والفرع وإدخال مبلغ أكبر من صفر.');
                            return;
                          }
                          setSheetState(() { isSubmitting = true; formError = null; });
                          try {
                            if (isEdit) {
                              await _api.post('/api/v1/expenses/${existing['id']}/update/', idempotencyKey: _uuid.v4(), body: {
                                'account_id': selectedAccountId,
                                'beneficiary_branch_id': selectedBranchId,
                              });
                            } else {
                              await _api.post('/api/v1/expenses/create/', idempotencyKey: _uuid.v4(), body: {
                                'account_id': selectedAccountId,
                                'beneficiary_branch_id': selectedBranchId,
                                'amount': amountController.text.trim(),
                                'reason': reasonController.text.trim(),
                              });
                            }
                            if (mounted) {
                              Navigator.pop(sheetContext);
                              AppFeedback.showSuccess(context, isEdit ? 'تم تحديث المصروف بنجاح' : 'تم تسجيل المصروف بنجاح');
                              await _loadExpenses();
                            }
                          } catch (e) {
                            if (ctx.mounted) setSheetState(() { isSubmitting = false; formError = e.toString(); });
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Text(isEdit ? 'حفظ التعديل' : 'تسجيل المصروف'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    amountController.dispose();
    reasonController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canCreate = auth.allows('addexpense');
    final canDelete = auth.isOwner &&
        ((auth.user?.isSuperuser == true) || auth.hasPermission('delete_cashinexpense'));
    final branches = auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches;
    final normQ = _normalizeArabic(_searchCtrl.text);
    final visibleExpenses = normQ.isEmpty
        ? _expenses
        : _expenses.where((exp) {
            final acc = exp['account'] as Map<String, dynamic>?;
            final br = exp['beneficiary_branch'] as Map<String, dynamic>?;
            final hay = _normalizeArabic(
              '${acc?['name'] ?? ''} ${acc?['parent_name'] ?? ''} ${exp['reason'] ?? ''} '
              '${br?['name'] ?? ''} ${exp['id'] ?? ''} ${exp['amount'] ?? ''}',
            );
            return hay.contains(normQ);
          }).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('سجل المصروفات'),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), tooltip: 'تحديث', onPressed: _loadExpenses)],
      ),
      floatingActionButton: canCreate ? FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('تسجيل مصروف', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
        onPressed: () => _showExpenseFormSheet(),
      ) : null,
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'ابحث بالبند أو البيان أو الفرع...',
                    prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
                    isDense: true,
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              _loadExpenses();
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 350), _loadExpenses);
                  },
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final preset in const [
                        ('all', 'كل الفترات'),
                        ('today', 'مصاريف اليوم'),
                        ('yesterday', 'أمس'),
                        ('month', 'هذا الشهر'),
                      ]) ...[
                        ChoiceChip(
                          label: Text(preset.$2, style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _datePreset == preset.$1 ? Colors.white : AppColors.textPrimary)),
                          selected: _datePreset == preset.$1,
                          selectedColor: AppColors.primaryDark,
                          onSelected: (_) {
                            setState(() => _datePreset = preset.$1);
                            _loadExpenses();
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.date_range_rounded),
                  label: Text(_datePreset == 'custom' && _customRange != null
                      ? '${_customRange!.start.toIso8601String().split('T').first} إلى ${_customRange!.end.toIso8601String().split('T').first}'
                      : 'اختيار فترة من إلى'),
                  onPressed: () async {
                    final range = await showDateRangePicker(
                      context: context, firstDate: DateTime(2000), lastDate: DateTime(2100),
                      initialDateRange: _customRange,
                    );
                    if (range == null || !mounted) return;
                    setState(() { _customRange = range; _datePreset = 'custom'; });
                    _loadExpenses();
                  },
                ),
                if (_accounts.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  InkWell(
                    onTap: () async {
                      final id = await _pickAccountOption(context, items: _accounts, selectedId: _selectedAccountId);
                      if (id == null || !mounted) return;
                      setState(() => _selectedAccountId = id);
                      _loadExpenses();
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(labelText: 'تصفية حسب حساب المصروف', isDense: true,
                        suffixIcon: _selectedAccountId == null ? const Icon(Icons.search_rounded) :
                          IconButton(icon: const Icon(Icons.clear), onPressed: () {
                            setState(() => _selectedAccountId = null);
                            _loadExpenses();
                          })),
                      child: Text(_accounts.where((a) => a['id'] == _selectedAccountId).firstOrNull?['name']?.toString() ?? 'كل الحسابات'),
                    ),
                  ),
                ],
                if (branches.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int?>(
                    isExpanded: true,
                    value: branches.any((b) => b.id == _selectedBranchId) ? _selectedBranchId : null,
                    decoration: const InputDecoration(labelText: 'تصفية حسب الفرع المستفيد', isDense: true),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('كل الفروع', style: TextStyle(fontFamily: 'Cairo'))),
                      ...branches.map((b) => DropdownMenuItem<int?>(value: b.id, child: Text(b.name, style: const TextStyle(fontFamily: 'Cairo')))),
                    ],
                    onChanged: (val) {
                      setState(() => _selectedBranchId = val);
                      _loadExpenses();
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final entry in const [('active', 'النشطة'), ('canceled', 'الملغاة'), ('all', 'الكل')]) ...[
                              ChoiceChip(
                                label: Text(entry.$2, style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _canceledFilter == entry.$1 ? Colors.white : AppColors.textPrimary)),
                                selected: _canceledFilter == entry.$1,
                                selectedColor: AppColors.primary,
                                onSelected: (_) {
                                  setState(() => _canceledFilter = entry.$1);
                                  _loadExpenses();
                                },
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'النتائج: $_summaryCount مصروف',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'الإجمالي: $_summaryTotal ج.م',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.error),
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
            child: _isLoading
                ? const AppLoadingView(message: 'جاري تحميل المصروفات...')
                : _error != null
                    ? AppErrorView(message: _error!, onRetry: _loadExpenses)
                    : visibleExpenses.isEmpty
                        ? AppEmptyView(
                            title: 'لا توجد مصروفات مطابقة',
                            icon: Icons.receipt_long_outlined,
                            actionLabel: 'تسجيل مصروف جديد',
                            onAction: canCreate ? () => _showExpenseFormSheet() : null,
                          )
                        : RefreshIndicator(
                            onRefresh: _loadExpenses,
                            color: AppColors.primary,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                              itemCount: visibleExpenses.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (ctx, i) {
                                final exp = visibleExpenses[i];
                                final isCanceled = exp['is_canceled'] == true;
                                final isStandalone = exp['is_standalone'] == true;
                                final isCustodyClaim = exp['is_custody_claim'] == true;
                                final shiftDone = !isStandalone && (exp['shift']?['is_done'] == true);
                                final accountName = (exp['account'] as Map<String, dynamic>?)?['name']?.toString() ?? 'مصروف';
                                final branchName = (exp['beneficiary_branch'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
                                final amount = exp['amount']?.toString() ?? '0.00';

                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: isCanceled ? AppColors.error.withValues(alpha: 0.3) : AppColors.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: isCanceled ? AppColors.dangerSoft : AppColors.primaryLight,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Icon(
                                              isCanceled ? Icons.cancel_outlined : Icons.monetization_on_outlined,
                                              color: isCanceled ? AppColors.error : AppColors.primary,
                                              size: 22,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  accountName,
                                                  style: TextStyle(
                                                    fontFamily: 'Cairo',
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.bold,
                                                    color: isCanceled ? AppColors.textMuted : AppColors.textPrimary,
                                                    decoration: isCanceled ? TextDecoration.lineThrough : null,
                                                  ),
                                                ),
                                                if ((exp['reason']?.toString() ?? '').isNotEmpty)
                                                  Text(exp['reason'].toString(), style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary)),
                                                const SizedBox(height: 4),
                                                Wrap(
                                                  spacing: 6,
                                                  runSpacing: 4,
                                                  crossAxisAlignment: WrapCrossAlignment.center,
                                                  children: [
                                                    AppStatusBadge(
                                                      label: isStandalone ? 'خزينة مباشرة' : 'ضمن وردية',
                                                      color: isStandalone ? AppColors.info : AppColors.accentAmber,
                                                    ),
                                                    Text('$branchName • ${exp['date'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '$amount ج.م',
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 15.5,
                                              fontWeight: FontWeight.w800,
                                              color: isCanceled ? AppColors.textMuted : AppColors.error,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!isCustodyClaim && ((isStandalone && !isCanceled) || !shiftDone || canDelete)) ...[
                                        const Divider(height: 16),
                                        Wrap(
                                          alignment: WrapAlignment.end,
                                          spacing: 4,
                                          children: [
                                            if (isStandalone && !isCanceled)
                                              TextButton.icon(
                                                icon: const Icon(Icons.edit_outlined, size: 17, color: AppColors.info),
                                                label: const Text('تعديل', style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.info)),
                                                onPressed: () => _showExpenseFormSheet(existing: exp),
                                              ),
                                            if (!shiftDone)
                                              TextButton.icon(
                                                icon: Icon(
                                                  isCanceled ? Icons.restore_rounded : Icons.cancel_outlined,
                                                  size: 17,
                                                  color: isCanceled ? AppColors.success : AppColors.error,
                                                ),
                                                label: Text(
                                                  isCanceled ? 'استعادة' : 'إلغاء المصروف',
                                                  style: TextStyle(
                                                    fontFamily: 'Cairo',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: isCanceled ? AppColors.success : AppColors.error,
                                                  ),
                                                ),
                                                onPressed: () => _toggleCancelRestore(exp),
                                              ),
                                            if (canDelete)
                                              TextButton.icon(
                                                icon: const Icon(Icons.delete_forever_outlined, size: 18, color: AppColors.error),
                                                label: const Text(
                                                  'حذف',
                                                  style: TextStyle(
                                                    fontFamily: 'Cairo',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.error,
                                                  ),
                                                ),
                                                onPressed: () => _deleteExpense(exp),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}

class _ExpenseAccountPickerSheet extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final int? selectedId;
  final String Function(String) normalize;

  const _ExpenseAccountPickerSheet({
    required this.items,
    this.selectedId,
    required this.normalize,
  });

  @override
  State<_ExpenseAccountPickerSheet> createState() => _ExpenseAccountPickerSheetState();
}

class _ExpenseAccountPickerSheetState extends State<_ExpenseAccountPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.normalize(_searchCtrl.text);
    final filtered = widget.items.where((item) {
      if (q.isEmpty) return true;
      final combined = widget.normalize('${item['name'] ?? ''} ${item['parent_name'] ?? ''}');
      return combined.contains(q);
    }).toList();
    final media = MediaQuery.of(context);
    final availableHeight = (media.size.height - media.viewInsets.bottom - 48).clamp(220.0, media.size.height * 0.65);

    return Padding(
      padding: EdgeInsets.only(left: 16, right: 16, top: 14, bottom: media.viewInsets.bottom + 14),
      child: SizedBox(
        height: availableHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('اختر بند المصروف', style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold)),
                ),
                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(hintText: 'ابحث باسم البند...', prefixIcon: Icon(Icons.search_rounded), isDense: true),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('لا توجد بنود مطابقة', style: TextStyle(fontFamily: 'Cairo', color: AppColors.textSecondary)))
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = filtered[idx];
                        final id = item['id'] as int;
                        final parentName = item['parent_name']?.toString() ?? '';
                        final isSel = id == widget.selectedId;
                        return ListTile(
                          dense: true,
                          selected: isSel,
                          selectedTileColor: AppColors.primaryLight,
                          title: Text('${item['name'] ?? ''}', style: TextStyle(fontFamily: 'Cairo', fontWeight: isSel ? FontWeight.bold : FontWeight.w600)),
                          subtitle: parentName.isNotEmpty ? Text(parentName, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5)) : null,
                          trailing: isSel ? const Icon(Icons.check_circle_rounded, color: AppColors.primary) : null,
                          onTap: () => Navigator.pop(context, id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
