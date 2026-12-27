import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/colors.dart';
import '../../core/navigation/module_tabs.dart';
import '../../core/network/api_client.dart';
import '../../features/drafts/document_drafts.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/numeric_keypad_sheet.dart';
import 'custody_tab.dart';
import 'executive_accounts_tab.dart';

class SafeScreen extends StatefulWidget {
  final int initialTab;
  final String? initialAction; // 'add_cashin' | 'add_advance' | 'set_balances'

  const SafeScreen({super.key, this.initialTab = 0, this.initialAction});

  @override
  State<SafeScreen> createState() => _SafeScreenState();
}

class _SafeScreenState extends State<SafeScreen> with SingleTickerProviderStateMixin {
  late ModuleTabs _tabController;
  final _uuid = const Uuid();
  bool _openingCreateShift = false;

  List<Map<String, dynamic>> _optBranches = [];
  List<Map<String, dynamic>> _optAllBranches = [];
  List<Map<String, dynamic>> _optShifts = [];
  List<Map<String, dynamic>> _optAccounts = [];
  List<Map<String, dynamic>> _optSuppliers = [];
  List<Map<String, dynamic>> _optEmployees = [];
  List<Map<String, dynamic>> _optCustodyEmployees = [];
  List<Map<String, dynamic>> _optExecutives = [];
  String _operationalDate = '';
  final GlobalKey<CustodyTabState> _custodyTabKey = GlobalKey<CustodyTabState>();
  final GlobalKey<ExecutiveAccountsTabState> _execTabKey = GlobalKey<ExecutiveAccountsTabState>();

  List<Map<String, dynamic>> _shiftsList = [];
  bool _isLoadingShifts = true;
  String? _shiftsError;
  String _shiftFilter = 'pending'; // pending | done | all
  Set<int> _selectedBranchIds = {};
  DateTimeRange? _shiftRange;
  ApiCancelToken? _shiftCancelToken;

  List<Map<String, dynamic>> _advances = [];
  bool _isLoadingAdvances = false;
  String? _advancesError;
  final TextEditingController _advSearchCtrl = TextEditingController();
  String _advDatePreset = 'all'; // all | today | yesterday | month
  String _advSummaryTotal = '0.00';
  int _advSummaryCount = 0;

  List<Map<String, dynamic>> _safeBalances = [];
  String _totalSafeBalance = '0.00';
  bool _isLoadingBalances = false;
  String? _balancesError;


  ApiClient get _api => context.read<ApiClient>();
  AuthProvider get _auth => context.read<AuthProvider>();
  bool get _createShiftOnly => widget.initialAction == 'add_cashin';
  bool get _canViewShifts => _auth.hasPermission('view_cashin');
  bool get _canCloseShift => _auth.hasPermission('add_cashin');
  bool get _canReviewShift => _canViewShifts && _auth.hasPermission('change_cashin');

  @override
  void initState() {
    super.initState();
    if (_createShiftOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openCreateShift();
      });
      return;
    }
    _tabController = ModuleTabs(context, this, widget.initialTab, const [
      ['safe_pending_transactions'],
      ['direct_advances'],
      ['employee_custody'],
      ['executive_accounts'],
      ['set_safe_balances'],
    ]);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) {
        if (_tabController.index == 0) _loadShifts();
        if (_tabController.index == 1) _loadAdvances();
        if (_tabController.index == 2) _custodyTabKey.currentState?.reload();
        if (_tabController.index == 3) _execTabKey.currentState?.reload();
        if (_tabController.index == 4) _loadBalances();
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_tabController.index != 3 && _tabController.index != 4) await _loadOptions();
      if (!mounted) return;
      await Future.wait([
        if (_tabController.index == 0) _loadShifts(),
        if (_tabController.index == 1) _loadAdvances(),
        if (_tabController.index == 4) _loadBalances(),
      ]);
      if (!mounted) return;
      if (widget.initialAction == 'add_advance') {
        _showAdvanceFormSheet();
      } else if (widget.initialAction == 'set_balances') {
        if (mounted) _showSetBalancesSheet();
      }
    });
  }

  @override
  void dispose() {
    _advSearchCtrl.dispose();
    if (!_createShiftOnly) _tabController.dispose();
    super.dispose();
  }

  Future<void> _openShiftDraft() async {
    try {
      if (_optBranches.isEmpty) await _loadOptions();
      if (!mounted) return;
      final draft = await pickDocumentDraft(context, _api, 'cashin');
      if (draft != null && mounted) await _showCashInFormSheet(draft: draft);
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _openCreateShift() async {
    if (!_canCloseShift || _openingCreateShift) return;
    _openingCreateShift = true;
    try {
      await _loadOptions();
      if (mounted) await _showCashInFormSheet();
    } finally {
      _openingCreateShift = false;
    }
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return [];
  }

  String _normalizeArabic(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp('[أإآ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
  }

  Widget _buildPickerField({
    required String label,
    required String valueText,
    required VoidCallback onTap,
    bool isPlaceholder = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          suffixIcon: const Icon(Icons.search_rounded, size: 20),
        ),
        child: Text(
          valueText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13.5,
            color: isPlaceholder ? AppColors.textSecondary : AppColors.textPrimary,
            fontWeight: isPlaceholder ? FontWeight.normal : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Future<int?> _pickSearchableOption(
    BuildContext ctx, {
    required String title,
    required List<Map<String, dynamic>> items,
    required String Function(Map<String, dynamic>) labelOf,
    String Function(Map<String, dynamic>)? subtitleOf,
    int? selectedId,
  }) {
    return showModalBottomSheet<int>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SearchablePickerSheet(
        title: title,
        items: items,
        labelOf: labelOf,
        subtitleOf: subtitleOf,
        selectedId: selectedId,
        normalize: _normalizeArabic,
      ),
    );
  }

  Future<void> _loadOptions() async {
    if (!_canCloseShift &&
        !_canReviewShift &&
        !_auth.allows('add_direct_advance') &&
        !_auth.allows('employee_custody')) {
      return;
    }
    try {
      final res = await _api.get('/api/v1/treasury/options/');
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _optBranches = _mapList(res['branches']);
          _optAllBranches = _mapList(res['all_branches']);
          _optShifts = _mapList(res['shifts']);
          _optAccounts = _mapList(res['accounts']);
          _optSuppliers = _mapList(res['suppliers']);
          _optEmployees = _mapList(res['employees']);
          _optCustodyEmployees = _mapList(res['custody_employees']);
          _optExecutives = _mapList(res['executives']);
          _operationalDate = res['operational_date']?.toString() ?? '';
        });
      }
    } catch (_) {
      // Fallback for users with add_direct_advance but without change_cashin/add_cashin
      if (!_auth.allows('direct_advances')) return;
      try {
        final empRes = await _api.get('/api/v1/hr/employees/', queryParams: {'is_active': 'true', 'page_size': '100'});
        if (empRes is Map<String, dynamic> && mounted) {
          setState(() => _optEmployees = _mapList(empRes['results']));
        }
      } catch (_) {}
    }
  }

  Future<void> _loadShifts() async {
    if (!mounted || _createShiftOnly || !_canViewShifts) return;
    _shiftCancelToken?.cancel();
    final token = ApiCancelToken();
    _shiftCancelToken = token;
    setState(() { _isLoadingShifts = true; _shiftsError = null; });
    try {
      final params = <String, dynamic>{
        'page_size': '100',
        if (_shiftFilter == 'pending') 'pending': 'true',
        if (_shiftFilter == 'done') 'done': 'true',
        if (_selectedBranchIds.isNotEmpty) 'branch_ids': _selectedBranchIds.toList(),
        if (_shiftRange != null) 'start_date': _shiftRange!.start.toIso8601String().split('T').first,
        if (_shiftRange != null) 'end_date': _shiftRange!.end.toIso8601String().split('T').first,
      };
      final res = await _api.get('/api/v1/treasury/shifts/', queryParams: params, cancelToken: token);
      if (token.isCancelled) return;
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _shiftsList = _mapList(res['results']);
          _isLoadingShifts = false;
        });
      }
    } catch (e) {
      if (token.isCancelled) return;
      if (mounted) setState(() { _shiftsError = e.toString(); _isLoadingShifts = false; });
    }
  }

  Map<String, String> _advancesDateParams() {
    final nowDt = DateTime.now();
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (_advDatePreset == 'today') {
      final s = fmt(nowDt);
      return {'start_date': s, 'end_date': s};
    }
    if (_advDatePreset == 'yesterday') {
      final y = nowDt.subtract(const Duration(days: 1));
      final s = fmt(y);
      return {'start_date': s, 'end_date': s};
    }
    if (_advDatePreset == 'month') {
      final first = DateTime(nowDt.year, nowDt.month, 1);
      return {'start_date': fmt(first), 'end_date': fmt(nowDt)};
    }
    return {};
  }

  Future<void> _loadAdvances() async {
    setState(() { _isLoadingAdvances = true; _advancesError = null; });
    try {
      final query = <String, String>{'page_size': '100', ..._advancesDateParams()};
      final q = _advSearchCtrl.text.trim();
      if (q.isNotEmpty) query['q'] = q;
      final res = await _api.get('/api/v1/treasury/advances/', queryParams: query);
      if (res is Map<String, dynamic> && mounted) {
        final list = _mapList(res['results']);
        final summary = res['summary'] is Map ? res['summary'] as Map : null;
        final fallbackSum = list.fold<double>(
          0,
          (acc, a) => acc + (double.tryParse('${a['amount'] ?? 0}') ?? 0),
        );
        setState(() {
          _advances = list;
          _advSummaryTotal = summary?['total_amount']?.toString() ?? fallbackSum.toStringAsFixed(2);
          _advSummaryCount = (summary?['count'] as int?) ?? list.length;
          _isLoadingAdvances = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _isLoadingAdvances = false; _advancesError = e.toString(); });
    }
  }

  Future<void> _loadBalances() async {
    if (!mounted || !_auth.allows('set_safe_balances')) return;
    setState(() { _isLoadingBalances = true; _balancesError = null; });
    try {
      final res = await _api.get('/api/v1/treasury/balances/');
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _safeBalances = _mapList(res['balances'] ?? res['results']);
          _totalSafeBalance = res['total']?.toString() ?? '0.00';
          _isLoadingBalances = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _isLoadingBalances = false; _balancesError = e.toString(); });
    }
  }

  Future<void> _approveShift(int shiftId) async {
    if (!_canReviewShift) return;
    final confirm = await AppConfirmDialog.show(
      context,
      title: 'اعتماد أمر التوريد',
      message: 'سيتم اعتماد التوريد وترحيل صافي النقدية والمحافظ إلى الخزائن وتسوية سدادات الموردين نهائياً. هل تريد الاستمرار؟',
      confirmLabel: 'اعتماد وترحيل',
    );
    if (!confirm) return;

    try {
      await _api.post('/api/v1/treasury/shifts/$shiftId/approve/', idempotencyKey: _uuid.v4(), body: const {});
      if (!mounted) return;
      AppFeedback.showSuccess(context, 'تم اعتماد أمر التوريد وترحيل الخزائن بنجاح');
      await Future.wait([_loadShifts(), _loadBalances()]);
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _showShiftDetailSheet(int shiftId) async {
    if (!_canViewShifts || _createShiftOnly) return;
    Map<String, dynamic>? detail;
    bool loading = true;
    String? detailError;
    bool initialLoaded = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> reload() async {
            setSheetState(() { loading = true; detailError = null; });
            try {
              final res = await _api.get('/api/v1/treasury/shifts/$shiftId/');
              if (res is Map<String, dynamic> && ctx.mounted) {
                setSheetState(() { detail = res; loading = false; });
              }
            } catch (e) {
              if (ctx.mounted) setSheetState(() { loading = false; detailError = e.toString(); });
            }
          }

          if (!initialLoaded) {
            initialLoaded = true;
            Future.microtask(reload);
          }

          final d = detail;
          final isDone = d?['is_done'] == true;
          final expenses = _mapList(d?['expenses']);
          final supplierPayments = _mapList(d?['supplier_payments']);
          final advances = _mapList(d?['employee_advances']);
          final execTransfers = _mapList(d?['executive_transfers']);

          return Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.90),
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: loading && d == null
                ? const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                  )
                : (detailError != null || d == null)
                    ? AppErrorView(message: detailError ?? 'تعذر تحميل تفاصيل التوريد', onRetry: reload)
                    : SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'توريد #${d['id']} • ${d['branch']?['name'] ?? ''}',
                                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                              ],
                            ),
                            Row(
                              children: [
                                Text('${d['shift_display'] ?? d['shift']} • ${d['date']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary)),
                                const Spacer(),
                                AppStatusBadge(label: isDone ? 'معتمد' : 'بانتظار المراجعة', color: isDone ? AppColors.success : AppColors.warning),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(16)),
                              child: Column(
                                children: [
                                  _kv('مبيعات النظام (المطلوب)', '${d['total_amount']} ج.م'),
                                  _kv('المبلغ الفعلي الإجمالي', '${d['real_amount']} ج.م', highlight: true),
                                  const Divider(height: 16),
                                  _kv('صافي النقدي المسلّم للخزنة (Cash)', '${d['cash']} ج.م'),
                                  _kv('إنستا باي (InstaPay)', '${d['insta']} ج.م'),
                                  _kv('فودافون كاش / محفظة', '${d['vodafone']} ج.م'),
                                  _kv('فيزا (Visa)', '${d['visa']} ج.م'),
                                  _kv('مرتجعات', '${d['returns']} ج.م'),
                                  _kv('عمولة توصيل', '${d['delivery_commission']} ج.م'),
                                ],
                              ),
                            ),
                            if ((d['notes']?.toString() ?? '').isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text('ملاحظات: ${d['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary)),
                            ],
                            if (expenses.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text('مصروفات الوردية (${expenses.length}):', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                              ...expenses.map((exp) {
                                final canceled = exp['is_canceled'] == true;
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${exp['account_name']} — ${exp['amount']} ج.م',
                                    style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, decoration: canceled ? TextDecoration.lineThrough : null),
                                  ),
                                  subtitle: Text('${exp['reason'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
                                  trailing: (_canReviewShift && !isDone && !canceled)
                                      ? TextButton(
                                          onPressed: () async {
                                            final ok = await AppConfirmDialog.show(
                                              ctx,
                                              title: 'إلغاء مصروف الوردية؟',
                                              message: 'سيتم رد قيمة المصروف إلى نقدية الوردية.',
                                              confirmLabel: 'إلغاء المصروف',
                                              isDestructive: true,
                                            );
                                            if (!ok) return;
                                            try {
                                              await _api.post('/api/v1/treasury/expenses/${exp['id']}/cancel/', body: const {});
                                              await reload();
                                              _loadShifts();
                                            } catch (e) {
                                              if (ctx.mounted) AppFeedback.showError(ctx, e.toString());
                                            }
                                          },
                                          child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: AppColors.error, fontSize: 12)),
                                        )
                                      : (canceled ? const AppStatusBadge(label: 'ملغي', color: AppColors.error) : null),
                                );
                              }),
                            ],
                            if (supplierPayments.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text('سداد الموردين (${supplierPayments.length}):', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                              ...supplierPayments.map((sp) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text('${sp['supplier_name']} — ${sp['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                                    subtitle: Text('${sp['notes'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
                                    trailing: _canReviewShift && !isDone
                                        ? TextButton(
                                            onPressed: () async {
                                              final ok = await AppConfirmDialog.show(
                                                ctx,
                                                title: 'إلغاء سداد المورد؟',
                                                message: 'سيتم حذف السداد من الوردية ورد المبلغ للنقدية.',
                                                confirmLabel: 'إلغاء',
                                                isDestructive: true,
                                              );
                                              if (!ok) return;
                                              try {
                                                await _api.post('/api/v1/treasury/supplier-payments/${sp['id']}/cancel/', body: const {});
                                                await reload();
                                                _loadShifts();
                                              } catch (e) {
                                                if (ctx.mounted) AppFeedback.showError(ctx, e.toString());
                                              }
                                            },
                                            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: AppColors.error, fontSize: 12)),
                                          )
                                        : null,
                                  )),
                            ],
                            if (advances.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text('سلف الموظفين بالوردية (${advances.length}):', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                              ...advances.map((adv) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text('${adv['employee']?['name'] ?? ''} — ${adv['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                                    subtitle: Text('${adv['notes'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11)),
                                    trailing: _canReviewShift && !isDone
                                        ? TextButton(
                                            onPressed: () async {
                                              final ok = await AppConfirmDialog.show(
                                                ctx,
                                                title: 'إلغاء السلفة؟',
                                                message: 'سيتم حذف السلفة من الوردية ورد المبلغ للنقدية.',
                                                confirmLabel: 'إلغاء',
                                                isDestructive: true,
                                              );
                                              if (!ok) return;
                                              try {
                                                await _api.post('/api/v1/treasury/shift-advances/${adv['id']}/cancel/', body: const {});
                                                await reload();
                                                _loadShifts();
                                              } catch (e) {
                                                if (ctx.mounted) AppFeedback.showError(ctx, e.toString());
                                              }
                                            },
                                            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: AppColors.error, fontSize: 12)),
                                          )
                                        : null,
                                  )),
                            ],
                            if (execTransfers.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text('تحويلات للإدارة العليا (${execTransfers.length}):', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                              ...execTransfers.map((tr) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: Text('${tr['owner']?['name'] ?? ''} — ${tr['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                                    subtitle: (tr['notes']?.toString() ?? '').isNotEmpty
                                        ? Text('${tr['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                                        : null,
                                    trailing: _canReviewShift && !isDone
                                        ? TextButton(
                                            onPressed: () async {
                                              final ok = await AppConfirmDialog.show(
                                                ctx,
                                                title: 'إلغاء التحويل؟',
                                                message: 'سيتم حذف التحويل من الوردية ورد المبلغ للنقدية.',
                                                confirmLabel: 'إلغاء',
                                                isDestructive: true,
                                              );
                                              if (!ok) return;
                                              try {
                                                await _api.post('/api/v1/treasury/shift-executive-transfers/${tr['id']}/cancel/', body: const {});
                                                await reload();
                                                _loadShifts();
                                              } catch (e) {
                                                if (ctx.mounted) AppFeedback.showError(ctx, e.toString());
                                              }
                                            },
                                            child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo', color: AppColors.error, fontSize: 12)),
                                          )
                                        : null,
                                  )),
                            ],
                            if (_canReviewShift && !isDone) ...[
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      icon: const Icon(Icons.edit_outlined, size: 18),
                                      label: const Text('تعديل التوريد'),
                                      onPressed: () {
                                        Navigator.pop(sheetCtx);
                                        _showCashInFormSheet(existing: d);
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: FilledButton.icon(
                                      icon: const Icon(Icons.check_circle_rounded, size: 18),
                                      label: const Text('اعتماد التوريد'),
                                      onPressed: () {
                                        Navigator.pop(sheetCtx);
                                        _approveShift(d['id'] as int);
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
          );
        },
      ),
    );
  }

  Widget _kv(String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: AppColors.textSecondary)),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: highlight ? 15 : 13.5,
              fontWeight: FontWeight.bold,
              color: highlight ? AppColors.primary : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showCashInFormSheet({Map<String, dynamic>? existing, Map<String, dynamic>? draft}) async {
    final isEdit = existing != null;
    final initial = existing ?? (draft == null ? null : Map<String, dynamic>.from(draft['payload'] as Map));
    final draftId = draft?['id']?.toString();
    if (isEdit ? !_canReviewShift : !_canCloseShift) return;
    final auth = context.read<AuthProvider>();
    final authBranches = auth.userBranches;
    final branchItems = _optBranches.isNotEmpty
        ? _optBranches
        : authBranches.map((b) => {'id': b.id, 'name': b.name}).toList();

    int? selectedBranch = initial != null
        ? (draftInt(initial['branch_id']) ?? draftInt(initial['branch']?['id']))
        : (branchItems.isNotEmpty ? branchItems.first['id'] as int? : null);
    if (selectedBranch != null && !branchItems.any((b) => b['id'] == selectedBranch)) {
      branchItems.add({'id': selectedBranch, 'name': initial?['branch']?['name'] ?? 'فرع #$selectedBranch'});
    }

    String selectedShift = initial != null ? (initial['shift']?.toString() ?? 'day') : 'day';
    final dateCtrl = TextEditingController(
      text: initial != null
          ? (initial['date']?.toString() ?? '')
          : (_operationalDate.isNotEmpty ? _operationalDate : DateTime.now().toIso8601String().split('T').first),
    );

    final totalSystemCtrl = TextEditingController(text: (initial?['total_amount'] ?? '0').toString());
    final cashCtrl = TextEditingController(text: (initial?['cash'] ?? '0').toString());
    final instaCtrl = TextEditingController(text: (initial?['insta'] ?? '0').toString());
    final vodafoneCtrl = TextEditingController(text: (initial?['vodafone'] ?? '0').toString());
    final visaCtrl = TextEditingController(text: (initial?['visa'] ?? '0').toString());
    final returnsCtrl = TextEditingController(text: (initial?['returns'] ?? '0').toString());
    final deliveryCommCtrl = TextEditingController(text: (initial?['delivery_commission'] ?? '0').toString());
    final notesCtrl = TextEditingController(text: initial?['notes']?.toString() ?? '');

    final allBranchOptions = _optAllBranches.isNotEmpty ? _optAllBranches : branchItems;
    final childExpenses = <Map<String, dynamic>>[
      if (initial != null)
        ..._mapList(initial['expenses'])
            .where((e) => e['is_canceled'] != true)
            .map((e) {
              final bObj = e['beneficiary_branch'] as Map<String, dynamic>?;
              return {
                'account_id': draftInt(e['account_id']),
                'parent_account_id': draftInt(e['parent_account_id']) ?? draftInt(_optAccounts.where((a) => a['id'] == draftInt(e['account_id'])).firstOrNull?['parent_id']),
                'account_name': e['account_name'] ?? _optAccounts.where((a) => a['id'] == draftInt(e['account_id'])).firstOrNull?['name'] ?? 'مصروف',
                'amount': e['amount'].toString(),
                'reason': e['reason'] ?? '',
                'beneficiary_branch_id': bObj?['id'] ?? draftInt(e['beneficiary_branch_id']) ?? selectedBranch,
                'beneficiary_branch_name': bObj?['name'] ?? allBranchOptions.where((b) => b['id'] == draftInt(e['beneficiary_branch_id'])).firstOrNull?['name'] ?? '',
              };
            }),
    ];
    final childSuppliers = <Map<String, dynamic>>[
      if (initial != null)
        ..._mapList(initial['supplier_payments']).map((s) => {
              'supplier_id': draftInt(s['supplier_id']),
              'supplier_name': s['supplier_name'] ?? _optSuppliers.where((v) => v['id'] == draftInt(s['supplier_id'])).firstOrNull?['name'] ?? 'مورد',
              'bill_id': draftInt(s['bill_id']),
              'amount': s['amount'].toString(),
              'notes': s['notes'] ?? '',
            }),
    ];
    final childAdvances = <Map<String, dynamic>>[
      if (initial != null)
        ..._mapList(initial['employee_advances']).map((a) {
          final emp = a['employee'] as Map<String, dynamic>?;
          return {
            'employee_id': emp?['id'] ?? draftInt(a['employee_id']),
            'employee_name': emp?['name'] ?? a['employee_name'] ?? _optEmployees.where((v) => v['id'] == draftInt(a['employee_id'])).firstOrNull?['name'] ?? 'موظف',
            'amount': a['amount'].toString(),
            'notes': a['notes'] ?? '',
          };
        }),
    ];
    final childExecutives = <Map<String, dynamic>>[
      if (initial != null)
        ..._mapList(initial['executive_transfers']).map((t) {
          final owner = t['owner'] as Map<String, dynamic>?;
          return {
            'owner_id': owner?['id'] ?? draftInt(t['owner_id']),
            'owner_name': owner?['name'] ?? t['owner_name'] ?? _optExecutives.where((v) => v['id'] == draftInt(t['owner_id'])).firstOrNull?['name'] ?? 'إدارة عليا',
            'amount': t['amount'].toString(),
            'notes': t['notes'] ?? '',
          };
        }),
    ];

    bool submitting = false;
    String? formError;

    double numOf(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

    final navigator = Navigator.of(context);
    late final ModalBottomSheetRoute<void> route;
    route = ModalBottomSheetRoute<void>(
      capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final childExpSum = childExpenses.fold<double>(0, (s, e) => s + (double.tryParse(e['amount'].toString()) ?? 0));
          final childSupSum = childSuppliers.fold<double>(0, (s, e) => s + (double.tryParse(e['amount'].toString()) ?? 0));
          final childAdvSum = childAdvances.fold<double>(0, (s, e) => s + (double.tryParse(e['amount'].toString()) ?? 0));
          final childExecSum = childExecutives.fold<double>(0, (s, e) => s + (double.tryParse(e['amount'].toString()) ?? 0));
          final computedReal = numOf(cashCtrl) +
              numOf(instaCtrl) +
              numOf(vodafoneCtrl) +
              numOf(visaCtrl) +
              numOf(returnsCtrl) +
              numOf(deliveryCommCtrl) +
              childExpSum +
              childSupSum +
              childAdvSum +
              childExecSum;
          final sysTotal = numOf(totalSystemCtrl);
          final hasDeficit = computedReal + 0.001 < sysTotal;

          Future<void> submitShift(bool approve, {bool saveDraft = false}) async {
            if (submitting || (!saveDraft && (hasDeficit || selectedBranch == null))) return;
            if (approve) {
              final confirmed = await AppConfirmDialog.show(ctx,
                title: 'حفظ واعتماد الوردية؟',
                message: 'سيتم حفظ التعديلات وترحيل الوردية إلى الخزائن.',
                confirmLabel: 'حفظ واعتماد',
              );
              if (!confirmed || !ctx.mounted) return;
            }
                              setSheetState(() { submitting = true; formError = null; });
                              final payload = <String, dynamic>{
                                if (approve) 'approve_after_save': true,
                                'branch_id': selectedBranch,
                                'shift': selectedShift,
                                'date': dateCtrl.text.trim(),
                                'total_amount': numOf(totalSystemCtrl).toStringAsFixed(2),
                                'real_amount': computedReal.toStringAsFixed(2),
                                'cash': numOf(cashCtrl).toStringAsFixed(2),
                                'insta': numOf(instaCtrl).toStringAsFixed(2),
                                'vodafone': numOf(vodafoneCtrl).toStringAsFixed(2),
                                'visa': numOf(visaCtrl).toStringAsFixed(2),
                                'returns': numOf(returnsCtrl).toStringAsFixed(2),
                                'delivery_commission': numOf(deliveryCommCtrl).toStringAsFixed(2),
                                'notes': notesCtrl.text.trim(),
                                'expenses': childExpenses
                                    .map((e) => {
                                          'account_id': e['account_id'],
                                          'amount': e['amount'],
                                          'reason': e['reason'] ?? '',
                                          'beneficiary_branch_id': e['beneficiary_branch_id'] ?? selectedBranch,
                                        })
                                    .toList(),
                                'supplier_payments': childSuppliers
                                    .map((s) => {
                                          'supplier_id': s['supplier_id'],
                                          if (s['bill_id'] != null) 'bill_id': s['bill_id'],
                                          'amount': s['amount'],
                                          'notes': s['notes'] ?? '',
                                        })
                                    .toList(),
                                'employee_advances': childAdvances
                                    .map((a) => {
                                          'employee_id': a['employee_id'],
                                          'amount': a['amount'],
                                          'notes': a['notes'] ?? '',
                                        })
                                    .toList(),
                                'executive_transfers': childExecutives
                                    .map((t) => {
                                          'owner_id': t['owner_id'],
                                          'amount': t['amount'],
                                          'notes': t['notes'] ?? '',
                                        })
                                    .toList(),
                              };
                              try {
                                final store = DocumentDraftStore(_api);
                                if (saveDraft) {
                                  await store.save('cashin', payload, id: draftId);
                                } else if (draftId != null) {
                                  await store.submit(draftId, payload);
                                } else if (isEdit) {
                                  await _api.post('/api/v1/treasury/shifts/${existing['id']}/update/', idempotencyKey: _uuid.v4(), body: payload);
                                } else {
                                  await _api.post('/api/v1/treasury/shifts/create/', idempotencyKey: _uuid.v4(), body: payload);
                                }
                                if (!mounted || !sheetCtx.mounted || !route.isCurrent) return;
                                Navigator.pop(sheetCtx);
                                AppFeedback.showSuccess(context, saveDraft ? 'تم حفظ المسودة' : approve ? 'تم حفظ واعتماد الوردية' : isEdit ? 'تم تحديث التوريد بنجاح' : 'تم تسجيل توريد الوردية بنجاح');
                                await _loadShifts();
                              } catch (e) {
                                if (ctx.mounted) setSheetState(() { submitting = false; formError = e.toString(); });
                              }
          }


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
                        Expanded(
                          child: Text(
                            isEdit ? 'تعديل أمر التوريد #${existing['id']}' : 'تسجيل توريد وردية جديد',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                      ],
                    ),
                    AppInlineError(message: formError),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            isExpanded: true,
                            value: branchItems.any((b) => b['id'] == selectedBranch) ? selectedBranch : null,
                            decoration: const InputDecoration(labelText: 'الفرع *', isDense: true),
                            items: branchItems
                                .map((b) => DropdownMenuItem<int>(value: b['id'] as int, child: Text('${b['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Cairo'))))
                                .toList(),
                            onChanged: (val) => setSheetState(() => selectedBranch = val),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            value: selectedShift,
                            decoration: const InputDecoration(labelText: 'الوردية *', isDense: true),
                            items: (_optShifts.isNotEmpty
                                    ? _optShifts
                                    : const [
                                        {'value': 'day', 'label': 'صباحية'},
                                        {'value': 'night', 'label': 'مسائية'},
                                        {'value': 'container', 'label': 'كونتنر'},
                                      ])
                                .map((s) => DropdownMenuItem<String>(value: s['value']?.toString() ?? 'day', child: Text('${s['label']}', style: const TextStyle(fontFamily: 'Cairo'))))
                                .toList(),
                            onChanged: (val) => setSheetState(() => selectedShift = val ?? 'day'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            readOnly: true,
                            decoration: const InputDecoration(labelText: 'تاريخ التشغيل', prefixIcon: Icon(Icons.calendar_today_rounded, size: 18), isDense: true),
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
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppNumericField(
                            controller: totalSystemCtrl,
                            label: 'مبيعات النظام *',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: AppNumericField(
                            controller: cashCtrl,
                            label: 'النقدية المسلّمة',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppNumericField(
                            controller: instaCtrl,
                            label: 'InstaPay',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: AppNumericField(
                            controller: vodafoneCtrl,
                            label: 'فودافون كاش',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppNumericField(
                            controller: visaCtrl,
                            label: 'فيزا (Visa)',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: AppNumericField(
                            controller: returnsCtrl,
                            label: 'مرتجعات',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: AppNumericField(
                            controller: deliveryCommCtrl,
                            label: 'عمولة دليفري',
                            unit: 'ج.م',
                            isDense: true,
                            onChanged: (_) => setSheetState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text('سلف الموظفين (${childAdvances.length})', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        if (_optEmployees.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('إضافة سلفة', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                            onPressed: () async {
                              final result = await showDialog<Map<String, dynamic>>(
                                context: ctx,
                                builder: (_) => _ShiftItemDialog(
                                  dialogTitle: 'سلفة موظف ضمن الوردية',
                                  pickerTitle: 'اختر الموظف',
                                  fieldLabel: 'الموظف *',
                                  placeholder: 'اختر الموظف...',
                                  amountLabel: 'مبلغ السلفة *',
                                  notesLabel: 'ملاحظات السلفة',
                                  quickAddValues: const [50, 100, 200, 500],
                                  items: _optEmployees,
                                  labelOf: (e) => '${e['name'] ?? ''}',
                                  subtitleOf: (e) {
                                    final br = e['branch_name']?.toString() ?? '';
                                    final job = e['job_title']?.toString() ?? '';
                                    return [job, br].where((s) => s.isNotEmpty).join(' — ');
                                  },
                                  pickOption: _pickSearchableOption,
                                ),
                              );
                              if (result != null) {
                                final empId = result['item_id'] as int;
                                final empName = _optEmployees.firstWhere((e) => e['id'] == empId)['name'];
                                setSheetState(() {
                                  childAdvances.add({
                                    'employee_id': empId,
                                    'employee_name': empName,
                                    'amount': result['amount'],
                                    'notes': result['notes'],
                                  });
                                });
                              }
                            },
                          )
                        else
                          const Text('لا يوجد موظفون', style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    ...childAdvances.asMap().entries.map((entry) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${entry.value['employee_name']} — ${entry.value['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                          subtitle: (entry.value['notes']?.toString() ?? '').isNotEmpty
                              ? Text('${entry.value['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                              : null,
                          trailing: IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                            onPressed: () => setSheetState(() => childAdvances.removeAt(entry.key)),
                          ),
                        )),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text('سدادات الموردين (${childSuppliers.length})', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        if (_optSuppliers.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('إضافة سداد', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                            onPressed: () async {
                              final result = await showDialog<Map<String, dynamic>>(
                                context: ctx,
                                builder: (_) => _ShiftItemDialog(
                                  dialogTitle: 'سداد مورد ضمن الوردية',
                                  pickerTitle: 'اختر المورد',
                                  fieldLabel: 'المورد *',
                                  placeholder: 'اختر المورد...',
                                  amountLabel: 'المبلغ المسدد *',
                                  notesLabel: 'ملاحظات / رقم الإيصال',
                                  quickAddValues: const [100, 200, 500, 1000],
                                  items: _optSuppliers,
                                  labelOf: (s) => '${s['name'] ?? ''}',
                                  pickOption: _pickSearchableOption,
                                ),
                              );
                              if (result != null) {
                                final supId = result['item_id'] as int;
                                final supName = _optSuppliers.firstWhere((s) => s['id'] == supId)['name'];
                                setSheetState(() {
                                  childSuppliers.add({
                                    'supplier_id': supId,
                                    'supplier_name': supName,
                                    'amount': result['amount'],
                                    'notes': result['notes'],
                                  });
                                });
                              }
                            },
                          )
                        else
                          const Text('لا يوجد موردون', style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    ...childSuppliers.asMap().entries.map((entry) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${entry.value['supplier_name']} — ${entry.value['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                          subtitle: (entry.value['notes']?.toString() ?? '').isNotEmpty
                              ? Text('${entry.value['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                              : null,
                          trailing: IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                            onPressed: () => setSheetState(() => childSuppliers.removeAt(entry.key)),
                          ),
                        )),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text('مصروفات من الوردية (${childExpenses.length})', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                        if (_optAccounts.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('إضافة مصروف', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                            onPressed: () async {
                              final result = await showDialog<Map<String, dynamic>>(
                                context: ctx,
                                builder: (_) => _ShiftExpenseDialog(
                                  accounts: _optAccounts,
                                  branches: allBranchOptions,
                                  defaultBranchId: selectedBranch,
                                  pickOption: _pickSearchableOption,
                                ),
                              );
                              if (result != null) {
                                final accId = result['account_id'] as int;
                                final expBranchId = result['beneficiary_branch_id'] as int? ?? selectedBranch;
                                final accName = _optAccounts.firstWhere((a) => a['id'] == accId)['name'];
                                final brName = allBranchOptions.where((b) => b['id'] == expBranchId).firstOrNull?['name']?.toString() ?? '';
                                setSheetState(() {
                                  childExpenses.add({
                                    'account_id': accId,
                                    'parent_account_id': result['parent_account_id'],
                                    'account_name': accName,
                                    'amount': result['amount'],
                                    'reason': result['reason'],
                                    'beneficiary_branch_id': expBranchId,
                                    'beneficiary_branch_name': brName,
                                  });
                                });
                              }
                            },
                          )
                        else
                          const Text('لا توجد بنود', style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    ...childExpenses.asMap().entries.map((entry) {
                      final bName = entry.value['beneficiary_branch_name']?.toString() ?? '';
                      final reason = entry.value['reason']?.toString() ?? '';
                      final subParts = [bName, reason].where((s) => s.isNotEmpty).join(' • ');
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${entry.value['account_name']} — ${entry.value['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                        subtitle: subParts.isNotEmpty
                            ? Text(subParts, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                            : null,
                        trailing: IconButton(
                          icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                          onPressed: () => setSheetState(() => childExpenses.removeAt(entry.key)),
                        ),
                      );
                    }),
                    if (_optExecutives.isNotEmpty || childExecutives.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text('تحويلات للإدارة العليا (${childExecutives.length})', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                          ),
                          if (_optExecutives.isNotEmpty)
                            TextButton.icon(
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('إضافة تحويل', style: TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                              onPressed: () async {
                                final result = await showDialog<Map<String, dynamic>>(
                                  context: ctx,
                                  builder: (_) => _ShiftItemDialog(
                                    dialogTitle: 'تحويل للإدارة العليا ضمن الوردية',
                                    pickerTitle: 'اختر الحساب',
                                    fieldLabel: 'الاسم *',
                                    placeholder: 'اختر الاسم...',
                                    amountLabel: 'المبلغ المحول *',
                                    notesLabel: 'بيان / ملاحظات',
                                    quickAddValues: const [500, 1000, 2000, 5000],
                                    items: _optExecutives,
                                    labelOf: (o) => '${o['name'] ?? ''}',
                                    pickOption: _pickSearchableOption,
                                  ),
                                );
                                if (result != null) {
                                  final ownerId = result['item_id'] as int;
                                  final ownerName = _optExecutives.firstWhere((o) => o['id'] == ownerId)['name'];
                                  setSheetState(() {
                                    childExecutives.add({
                                      'owner_id': ownerId,
                                      'owner_name': ownerName,
                                      'amount': result['amount'],
                                      'notes': result['notes'],
                                    });
                                  });
                                }
                              },
                            ),
                        ],
                      ),
                      ...childExecutives.asMap().entries.map((entry) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${entry.value['owner_name']} — ${entry.value['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                            subtitle: (entry.value['notes']?.toString() ?? '').isNotEmpty
                                ? Text('${entry.value['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11))
                                : null,
                            trailing: IconButton(
                              icon: const Icon(Icons.remove_circle_outline, color: AppColors.error, size: 19),
                              onPressed: () => setSheetState(() => childExecutives.removeAt(entry.key)),
                            ),
                          )),
                    ],
                    const SizedBox(height: 10),
                    TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات التوريد', isDense: true)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: hasDeficit ? AppColors.dangerSoft : AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              hasDeficit ? 'عجز (الفعلي أقل من مبيعات النظام!)' : 'الإجمالي الفعلي المحسوب:',
                              style: TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: hasDeficit ? AppColors.error : AppColors.primaryDark),
                            ),
                          ),
                          Text(
                            '${computedReal.toStringAsFixed(2)} ج.م',
                            style: TextStyle(fontFamily: 'Cairo', fontSize: 15.5, fontWeight: FontWeight.w800, color: hasDeficit ? AppColors.error : AppColors.primaryDark),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (!isEdit)
                      TextButton.icon(
                        onPressed: submitting ? null : () => submitShift(false, saveDraft: true),
                        icon: const Icon(Icons.save_outlined), label: const Text('حفظ كمسودة'),
                      ),
                    FilledButton(
                      onPressed: submitting || hasDeficit || selectedBranch == null ? null : () => submitShift(false),
                      child: submitting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(isEdit ? 'حفظ التعديلات' : 'إرسال أمر التوريد'),
                    ),
                    if (isEdit) ...[
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: submitting || hasDeficit || selectedBranch == null ? null : () => submitShift(true),
                        icon: const Icon(Icons.verified_rounded), label: const Text('حفظ واعتماد الوردية'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    await navigator.push(route);
    await route.completed;
    dateCtrl.dispose();
    totalSystemCtrl.dispose();
    cashCtrl.dispose();
    instaCtrl.dispose();
    vodafoneCtrl.dispose();
    visaCtrl.dispose();
    returnsCtrl.dispose();
    deliveryCommCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _showAdvanceFormSheet({Map<String, dynamic>? existing}) async {
    if (_optEmployees.isEmpty) await _loadOptions();
    if (!mounted) return;

    final isEdit = existing != null;
    int? selectedEmployeeId = isEdit
        ? (existing['employee']?['id'] as int?)
        : (_optEmployees.isNotEmpty ? _optEmployees.first['id'] as int? : null);
    final amountCtrl = TextEditingController(text: isEdit ? (existing['amount'] ?? '').toString() : '');
    final dateCtrl = TextEditingController(
      text: isEdit ? (existing['date'] ?? '').toString() : DateTime.now().toIso8601String().split('T').first,
    );
    final notesCtrl = TextEditingController(text: existing?['notes']?.toString() ?? '');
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
            padding: const EdgeInsets.all(22),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEdit ? 'تعديل سلفة الموظف' : 'صرف سلفة موظف مباشرة من الخزينة',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AppInlineError(message: formError),
                  if (!isEdit) ...[
                    Builder(builder: (bCtx) {
                      final chosenEmp = _optEmployees.where((e) => e['id'] == selectedEmployeeId).firstOrNull;
                      final empText = chosenEmp == null
                          ? 'اختر الموظف المستفيد...'
                          : '${chosenEmp['name']}${(chosenEmp['branch_name']?.toString() ?? '').isNotEmpty ? ' (${chosenEmp['branch_name']})' : ''}';
                      return _buildPickerField(
                        label: 'الموظف المستفيد *',
                        valueText: empText,
                        isPlaceholder: chosenEmp == null,
                        onTap: () async {
                          final picked = await _pickSearchableOption(
                            bCtx,
                            title: 'اختر الموظف المستفيد',
                            items: _optEmployees,
                            labelOf: (e) => '${e['name'] ?? ''}',
                            subtitleOf: (e) => '${e['branch_name'] ?? ''}',
                            selectedId: selectedEmployeeId,
                          );
                          if (picked != null) setSheetState(() => selectedEmployeeId = picked);
                        },
                      );
                    }),
                    const SizedBox(height: 12),
                  ],
                  AppNumericField(
                    controller: amountCtrl,
                    label: 'مبلغ السلفة *',
                    unit: 'ج.م',
                    quickAddValues: const [50, 100, 200, 500],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: dateCtrl,
                    readOnly: true,
                    decoration: const InputDecoration(labelText: 'تاريخ الصرف', prefixIcon: Icon(Icons.calendar_today_rounded, size: 18)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.tryParse(dateCtrl.text) ?? DateTime.now(),
                        firstDate: DateTime(2023),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setSheetState(() => dateCtrl.text = picked.toIso8601String().split('T').first);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(controller: notesCtrl, decoration: const InputDecoration(labelText: 'ملاحظات السلفة')),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            final amt = double.tryParse(amountCtrl.text.trim()) ?? 0;
                            if (!isEdit && selectedEmployeeId == null) {
                              setSheetState(() => formError = 'يرجى اختيار الموظف.');
                              return;
                            }
                            if (amt <= 0) {
                              setSheetState(() => formError = 'يرجى إدخال مبلغ سلفة أكبر من صفر.');
                              return;
                            }
                            setSheetState(() { submitting = true; formError = null; });
                            try {
                              if (isEdit) {
                                await _api.post(
                                  '/api/v1/treasury/advances/${existing['id']}/update/',
                                  idempotencyKey: _uuid.v4(),
                                  body: {'amount': amountCtrl.text.trim(), 'date': dateCtrl.text.trim(), 'notes': notesCtrl.text.trim()},
                                );
                              } else {
                                await _api.post(
                                  '/api/v1/treasury/advances/create/',
                                  idempotencyKey: _uuid.v4(),
                                  body: {
                                    'employee_id': selectedEmployeeId,
                                    'amount': amountCtrl.text.trim(),
                                    'date': dateCtrl.text.trim(),
                                    'notes': notesCtrl.text.trim(),
                                  },
                                );
                              }
                              if (!mounted) return;
                              Navigator.pop(sheetCtx);
                              AppFeedback.showSuccess(context, isEdit ? 'تم تعديل السلفة بنجاح' : 'تم صرف السلفة وخصمها من الخزينة');
                              await Future.wait([
                                _loadAdvances(),
                                _loadBalances(),
                                if (isEdit && existing['cash_in_id'] != null) _loadShifts(),
                              ]);
                            } catch (e) {
                              if (ctx.mounted) setSheetState(() { submitting = false; formError = e.toString(); });
                            }
                          },
                    child: submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Text(isEdit ? 'حفظ التعديلات' : 'صرف السلفة'),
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

  Future<void> _showSetBalancesSheet() async {
    if (_safeBalances.isEmpty) {
      await _loadBalances();
      if (!mounted) return;
      if (_balancesError != null || _safeBalances.isEmpty) {
        AppFeedback.showError(context, _balancesError ?? 'تعذر تحميل أرصدة الخزائن الحالية قبل التعديل.');
        return;
      }
    }

    String amountFor(String name) {
      final row = _safeBalances.where((b) => b['name'] == name).firstOrNull;
      return row?['amount']?.toString() ?? '0.00';
    }

    final cashC = TextEditingController(text: amountFor('cash'));
    final instaC = TextEditingController(text: amountFor('instapay'));
    final walletC = TextEditingController(text: amountFor('wallet'));
    final visaC = TextEditingController(text: amountFor('visa'));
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
            padding: const EdgeInsets.all(22),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('ضبط وتعديل أرصدة الخزائن', style: TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold))),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  AppInlineError(message: formError),
                  AppNumericField(controller: cashC, label: 'الخزنة النقدية الرئيسية (Cash)', unit: 'ج.م'),
                  const SizedBox(height: 10),
                  AppNumericField(controller: instaC, label: 'حساب InstaPay', unit: 'ج.م'),
                  const SizedBox(height: 10),
                  AppNumericField(controller: walletC, label: 'المحفظة الإلكترونية (Vodafone Cash)', unit: 'ج.م'),
                  const SizedBox(height: 10),
                  AppNumericField(controller: visaC, label: 'حساب الفيزا (Visa)', unit: 'ج.م'),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: submitting
                        ? null
                        : () async {
                            for (final pair in [('النقدية', cashC), ('InstaPay', instaC), ('المحفظة', walletC), ('الفيزا', visaC)]) {
                              final v = double.tryParse(pair.$2.text.trim());
                              if (v == null || v < 0) {
                                setSheetState(() => formError = 'أدخل رصيداً صالحاً لحساب ${pair.$1}.');
                                return;
                              }
                            }
                            setSheetState(() { submitting = true; formError = null; });
                            try {
                              await _api.post('/api/v1/treasury/balances/set/', idempotencyKey: _uuid.v4(), body: {
                                'cash': cashC.text.trim(),
                                'instapay': instaC.text.trim(),
                                'wallet': walletC.text.trim(),
                                'visa': visaC.text.trim(),
                              });
                              if (!mounted) return;
                              Navigator.pop(sheetCtx);
                              AppFeedback.showSuccess(context, 'تم تحديث أرصدة الخزائن بنجاح');
                              await _loadBalances();
                            } catch (e) {
                              if (ctx.mounted) setSheetState(() { submitting = false; formError = e.toString(); });
                            }
                          },
                    child: submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('حفظ الأرصدة الجديدة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    cashC.dispose();
    instaC.dispose();
    walletC.dispose();
    visaC.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_createShiftOnly) {
      return Scaffold(
        appBar: AppBar(title: const Text('أمر توريد جديد'), actions: [
          if (_canCloseShift) IconButton(tooltip: 'مسوداتي', icon: const Icon(Icons.description_outlined), onPressed: _openShiftDraft),
        ]),
        body: _canCloseShift
            ? Center(
                child: FilledButton.icon(
                  onPressed: _openCreateShift,
                  icon: const Icon(Icons.add_card_rounded),
                  label: const Text('تسجيل توريد وردية'),
                ),
              )
            : const SizedBox.shrink(),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('الخزينة والعهد والورديات'),
        bottom: _tabController.bar(const [
          Tab(text: 'الورديات'),
          Tab(text: 'سلف الموظفين'),
          Tab(text: 'عهد الموظفين'),
          Tab(text: 'الإدارة العليا'),
          Tab(text: 'أرصدة الخزائن'),
        ]),
        actions: [
          if (_canCloseShift && _tabController.index == 0)
            IconButton(tooltip: 'مسودات التوريد', icon: const Icon(Icons.description_outlined), onPressed: _openShiftDraft),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
            onPressed: () {
              if (_tabController.index == 0) _loadShifts();
              if (_tabController.index == 1) _loadAdvances();
              if (_tabController.index == 2) _custodyTabKey.currentState?.reload();
              if (_tabController.index == 3) _execTabKey.currentState?.reload();
              if (_tabController.index == 4) _loadBalances();
            },
          ),
        ],
      ),
      floatingActionButton: _tabController.index != 0 || _canCloseShift
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: Icon(
                _tabController.index == 0
                    ? Icons.add_card_rounded
                    : _tabController.index == 1
                        ? Icons.money_off_rounded
                        : _tabController.index == 2
                            ? Icons.account_balance_wallet_rounded
                            : _tabController.index == 3
                                ? Icons.workspace_premium_rounded
                                : Icons.tune_rounded,
              ),
              label: Text(
                _tabController.index == 0
                    ? 'تسجيل توريد وردية'
                    : _tabController.index == 1
                        ? 'صرف سلفة موظف'
                        : _tabController.index == 2
                            ? 'صرف عهدة موظف'
                            : _tabController.index == 3
                                ? 'تسجيل حركة إدارة عليا'
                                : 'ضبط أرصدة الخزائن',
                style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              ),
              onPressed: () {
                if (_tabController.index == 0) _showCashInFormSheet();
                if (_tabController.index == 1) _showAdvanceFormSheet();
                if (_tabController.index == 2) _custodyTabKey.currentState?.openIssueSheet();
                if (_tabController.index == 3) _execTabKey.currentState?.openCreateSheet();
                if (_tabController.index == 4) _showSetBalancesSheet();
              },
            )
          : null,
      body: _tabController.view([
        _canViewShifts ? _buildShiftsTab() : const SizedBox.shrink(),
        _buildAdvancesTab(),
        CustodyTab(
          key: _custodyTabKey,
          api: _api,
          employees: _optCustodyEmployees.isNotEmpty ? _optCustodyEmployees : _optEmployees,
          accounts: _optAccounts,
          suppliers: _optSuppliers,
          branches: _optAllBranches.isNotEmpty ? _optAllBranches : _optBranches,
          pickOption: _pickSearchableOption,
          onEnsureOptions: _loadOptions,
          onSafeChanged: _loadBalances,
        ),
        ExecutiveAccountsTab(
          key: _execTabKey,
          api: _api,
          onSafeChanged: _loadBalances,
        ),
        _buildBalancesTab(),
      ]),
    );
  }

  Future<void> _pickShiftBranches() async {
    final selected = Set<int>.from(_selectedBranchIds);
    String query = '';
    final result = await showDialog<Set<int>>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (ctx, update) {
        final options = _optBranches.where((b) =>
          _normalizeArabic(b['name'].toString()).contains(_normalizeArabic(query))).toList();
        return AlertDialog(
          title: const Text('اختيار الفروع'),
          content: SizedBox(
            width: 420, height: 360,
            child: Column(children: [
              TextField(onChanged: (v) => update(() => query = v),
                decoration: const InputDecoration(hintText: 'ابحث عن فرع', prefixIcon: Icon(Icons.search))),
              Expanded(child: ListView(children: [
                for (final b in options) CheckboxListTile(
                  value: selected.contains(b['id']),
                  title: Text(b['name'].toString()),
                  onChanged: (v) => update(() {
                    if (v == true) { selected.add(b['id'] as int); }
                    else { selected.remove(b['id']); }
                  }),
                ),
              ])),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => update(selected.clear), child: const Text('كل الفروع')),
            FilledButton(onPressed: () => Navigator.pop(dialog, selected), child: const Text('تطبيق')),
          ],
        );
      }),
    );
    if (result == null || !mounted) return;
    setState(() => _selectedBranchIds = result);
    await _loadShifts();
  }

  Future<void> _pickShiftRange() async {
    final result = await showDateRangePicker(
      context: context, firstDate: DateTime(2000), lastDate: DateTime(2100),
      initialDateRange: _shiftRange,
    );
    if (result == null || !mounted) return;
    setState(() => _shiftRange = result);
    await _loadShifts();
  }

  Widget _buildShiftsTab() {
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
                    for (final entry in const [('pending', 'المعلقة'), ('done', 'المعتمدة'), ('all', 'الكل')]) ...[
                      ChoiceChip(
                        label: Text(entry.$2, style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _shiftFilter == entry.$1 ? Colors.white : AppColors.textPrimary)),
                        selected: _shiftFilter == entry.$1,
                        selectedColor: AppColors.primary,
                        onSelected: (_) {
                          setState(() => _shiftFilter = entry.$1);
                          _loadShifts();
                        },
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickShiftBranches,
                icon: const Icon(Icons.store_outlined),
                label: Text(_selectedBranchIds.isEmpty ? 'كل الفروع المصرح بها' : 'الفروع المختارة (' + _selectedBranchIds.length.toString() + ')'),
              ),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  onPressed: _pickShiftRange, icon: const Icon(Icons.date_range_outlined),
                  label: Text(_shiftRange == null ? 'الفترة من إلى' :
                    _shiftRange!.start.toIso8601String().split('T').first + ' — ' + _shiftRange!.end.toIso8601String().split('T').first,
                    overflow: TextOverflow.ellipsis),
                )),
                if (_shiftRange != null) IconButton(
                  tooltip: 'مسح الفترة', icon: const Icon(Icons.clear),
                  onPressed: () { setState(() => _shiftRange = null); _loadShifts(); },
                ),
              ]),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _isLoadingShifts
              ? const AppLoadingView(message: 'جاري تحميل أوامر التوريد...')
              : _shiftsError != null
                  ? AppErrorView(message: _shiftsError!, onRetry: _loadShifts)
                  : _shiftsList.isEmpty
                      ? AppEmptyView(
                          title: 'لا توجد أوامر توريد مطابقة',
                          actionLabel: 'تسجيل توريد جديد',
                          onAction: _canCloseShift ? () => _showCashInFormSheet() : null,
                        )
                      : RefreshIndicator(
                          onRefresh: _loadShifts,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                            itemCount: _shiftsList.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final s = _shiftsList[i];
                              final isDone = s['is_done'] == true;
                              final branchName = s['branch']?['name']?.toString() ?? 'الفرع';
                              final shiftLabel = s['shift_display']?.toString() ?? s['shift']?.toString() ?? '';
                              return InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _showShiftDetailSheet(s['id'] as int),
                                child: Container(
                                  padding: const EdgeInsets.all(15),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: isDone ? AppColors.primaryLight : AppColors.warningSoft,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Icon(isDone ? Icons.verified_rounded : Icons.lock_clock_rounded, color: isDone ? AppColors.primary : AppColors.warning, size: 22),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '#${s['id']} • $branchName ($shiftLabel)',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold),
                                                ),
                                                Text(
                                                  '${s['date']} • نقدي: ${s['cash']} ج.م',
                                                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Column(
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              Text('${s['real_amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.primary)),
                                              const SizedBox(height: 2),
                                              AppStatusBadge(label: isDone ? 'معتمد' : 'معلق', color: isDone ? AppColors.success : AppColors.warning),
                                            ],
                                          ),
                                        ],
                                      ),
                                      if (!isDone) ...[
                                        const Divider(height: 18),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.end,
                                          children: [
                                            TextButton(
                                              onPressed: () => _showShiftDetailSheet(s['id'] as int),
                                              child: Text(_canReviewShift ? 'تفاصيل ومراجعة' : 'التفاصيل', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5)),
                                            ),
                                            if (_canReviewShift) const SizedBox(width: 8),
                                            if (_canReviewShift) FilledButton.icon(
                                              icon: const Icon(Icons.check_circle_rounded, size: 16),
                                              label: const Text('اعتماد سريع', style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold)),
                                              onPressed: () => _approveShift(s['id'] as int),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _buildAdvancesTab() {
    final normQ = _normalizeArabic(_advSearchCtrl.text);
    final visibleAdvances = normQ.isEmpty
        ? _advances
        : _advances.where((adv) {
            final hay = _normalizeArabic(
              '${adv['employee']?['name'] ?? ''} ${adv['employee']?['branch_name'] ?? ''} '
              '${adv['source_branch_name'] ?? ''} ${adv['notes'] ?? ''} ${adv['cash_in_id'] ?? ''}',
            );
            return hay.contains(normQ);
          }).toList();

    final hasActiveFilter = _advDatePreset != 'all' || _advSearchCtrl.text.trim().isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _advSearchCtrl,
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم الموظف أو الملاحظات أو الفرع...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        suffixIcon: _advSearchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _advSearchCtrl.clear();
                                  _loadAdvances();
                                },
                              )
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => _loadAdvances(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _loadAdvances,
                    style: FilledButton.styleFrom(minimumSize: const Size(52, 42)),
                    child: const Text('بحث', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in const [
                      ('all', 'الكل'),
                      ('today', 'سلف اليوم'),
                      ('yesterday', 'أمس'),
                      ('month', 'هذا الشهر'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: ChoiceChip(
                          label: Text(preset.$2, style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold)),
                          selected: _advDatePreset == preset.$1,
                          onSelected: (_) {
                            setState(() => _advDatePreset = preset.$1);
                            _loadAdvances();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'النتائج: $_advSummaryCount سلفة',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'الإجمالي: $_advSummaryTotal ج.م',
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
        Expanded(
          child: _isLoadingAdvances
              ? const AppLoadingView(message: 'جاري تحميل سلف الموظفين...')
              : _advancesError != null
                  ? AppErrorView(message: _advancesError!, onRetry: _loadAdvances)
                  : visibleAdvances.isEmpty
                      ? AppEmptyView(
                          title: hasActiveFilter ? 'لا توجد سلف مطابقة للبحث' : 'لا توجد سلف مسجلة',
                          actionLabel: hasActiveFilter ? 'عرض كل السلف' : 'صرف سلفة موظف',
                          onAction: hasActiveFilter
                              ? () {
                                  _advSearchCtrl.clear();
                                  setState(() => _advDatePreset = 'all');
                                  _loadAdvances();
                                }
                              : () => _showAdvanceFormSheet(),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadAdvances,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                            itemCount: visibleAdvances.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (ctx, i) {
                              final adv = visibleAdvances[i];
                              final cashInId = adv['cash_in_id'];
                              final canEdit = cashInId == null || (adv['is_approved'] != true && _canReviewShift);
                              final sourceText = cashInId != null
                                  ? '${adv['source_branch_name'] ?? 'وردية'} (#$cashInId)'
                                  : 'خزينة الشركة';
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(12)),
                                      child: const Icon(Icons.money_off_rounded, color: AppColors.error, size: 22),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(adv['employee']?['name']?.toString() ?? '', style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold)),
                                          Text(
                                            '${adv['date'] ?? ''} • $sourceText${adv['notes'] != null && adv['notes'].toString().isNotEmpty ? " • ${adv['notes']}" : ""}',
                                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text('${adv['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.error)),
                                    if (canEdit)
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined, size: 20, color: AppColors.info),
                                        onPressed: () => _showAdvanceFormSheet(existing: adv),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _buildBalancesTab() {
    if (_isLoadingBalances) return const AppLoadingView(message: 'جاري تحميل أرصدة الخزائن...');
    if (_balancesError != null) return AppErrorView(message: _balancesError!, onRetry: _loadBalances);
    return RefreshIndicator(
      onRefresh: _loadBalances,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('إجمالي السيولة بجميع الخزائن', style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: Colors.white70)),
                const SizedBox(height: 6),
                Text('$_totalSafeBalance ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ..._safeBalances.map((safe) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.account_balance_wallet_rounded, color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(safe['label']?.toString() ?? safe['name']?.toString() ?? '', style: const TextStyle(fontFamily: 'Cairo', fontSize: 15, fontWeight: FontWeight.bold)),
                    ),
                    Text('${safe['amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                  ],
                ),
              )),
        ],
      ),
    );
  }
}

class _SearchablePickerSheet extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> items;
  final String Function(Map<String, dynamic>) labelOf;
  final String Function(Map<String, dynamic>)? subtitleOf;
  final int? selectedId;
  final String Function(String) normalize;

  const _SearchablePickerSheet({
    required this.title,
    required this.items,
    required this.labelOf,
    this.subtitleOf,
    this.selectedId,
    required this.normalize,
  });

  @override
  State<_SearchablePickerSheet> createState() => _SearchablePickerSheetState();
}

class _SearchablePickerSheetState extends State<_SearchablePickerSheet> {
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
      final combined = widget.normalize(
        '${widget.labelOf(item)} ${widget.subtitleOf?.call(item) ?? ''}',
      );
      return combined.contains(q);
    }).toList();
    final media = MediaQuery.of(context);
    final availableHeight = (media.size.height - media.viewInsets.bottom - 48).clamp(220.0, media.size.height * 0.65);

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 14,
        bottom: media.viewInsets.bottom + 14,
      ),
      child: SizedBox(
        height: availableHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                hintText: 'ابحث بالاسم...',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'لا توجد نتائج مطابقة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: AppColors.textSecondary,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final item = filtered[idx];
                        final id = item['id'] as int;
                        final sub = widget.subtitleOf?.call(item) ?? '';
                        final isSel = id == widget.selectedId;
                        return ListTile(
                          dense: true,
                          selected: isSel,
                          selectedTileColor: AppColors.primaryLight,
                          title: Text(
                            widget.labelOf(item),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: isSel ? FontWeight.bold : FontWeight.w600,
                            ),
                          ),
                          subtitle: sub.isNotEmpty
                              ? Text(
                                  sub,
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 11.5,
                                  ),
                                )
                              : null,
                          trailing: isSel
                              ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
                              : null,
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

typedef _SearchOptionPicker = Future<int?> Function(
  BuildContext ctx, {
  required String title,
  required List<Map<String, dynamic>> items,
  required String Function(Map<String, dynamic>) labelOf,
  String Function(Map<String, dynamic>)? subtitleOf,
  int? selectedId,
});

class _ShiftItemDialog extends StatefulWidget {
  final String dialogTitle;
  final String pickerTitle;
  final String fieldLabel;
  final String placeholder;
  final String amountLabel;
  final String notesLabel;
  final List<double> quickAddValues;
  final List<Map<String, dynamic>> items;
  final String Function(Map<String, dynamic>) labelOf;
  final String Function(Map<String, dynamic>)? subtitleOf;
  final _SearchOptionPicker pickOption;

  const _ShiftItemDialog({
    required this.dialogTitle,
    required this.pickerTitle,
    required this.fieldLabel,
    required this.placeholder,
    required this.amountLabel,
    required this.notesLabel,
    required this.quickAddValues,
    required this.items,
    required this.labelOf,
    this.subtitleOf,
    required this.pickOption,
  });

  @override
  State<_ShiftItemDialog> createState() => _ShiftItemDialogState();
}

class _ShiftItemDialogState extends State<_ShiftItemDialog> {
  late int? _selectedId = widget.items.isNotEmpty ? widget.items.first['id'] as int? : null;
  final _amtCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _amtCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chosen = widget.items.where((e) => e['id'] == _selectedId).firstOrNull;
    final sub = chosen != null ? (widget.subtitleOf?.call(chosen) ?? '') : '';
    final valueText = chosen == null
        ? widget.placeholder
        : (sub.isNotEmpty ? '${widget.labelOf(chosen)} — $sub' : widget.labelOf(chosen));

    return AlertDialog(
      title: Text(widget.dialogTitle, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15.5)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () async {
                final picked = await widget.pickOption(
                  context,
                  title: widget.pickerTitle,
                  items: widget.items,
                  labelOf: widget.labelOf,
                  subtitleOf: widget.subtitleOf,
                  selectedId: _selectedId,
                );
                if (picked != null && mounted) setState(() => _selectedId = picked);
              },
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: widget.fieldLabel,
                  isDense: true,
                  suffixIcon: const Icon(Icons.search_rounded, size: 20),
                ),
                child: Text(
                  valueText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    color: chosen == null ? AppColors.textSecondary : AppColors.textPrimary,
                    fontWeight: chosen == null ? FontWeight.normal : FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            AppNumericField(
              controller: _amtCtrl,
              label: widget.amountLabel,
              unit: 'ج.م',
              quickAddValues: widget.quickAddValues,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              decoration: InputDecoration(labelText: widget.notesLabel, isDense: true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
            if (_selectedId == null || amt <= 0) return;
            Navigator.pop(context, {
              'item_id': _selectedId,
              'amount': _amtCtrl.text.trim(),
              'notes': _notesCtrl.text.trim(),
            });
          },
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}

class _ShiftExpenseDialog extends StatefulWidget {
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> branches;
  final int? defaultBranchId;
  final _SearchOptionPicker pickOption;

  const _ShiftExpenseDialog({
    required this.accounts,
    required this.branches,
    required this.defaultBranchId,
    required this.pickOption,
  });

  @override
  State<_ShiftExpenseDialog> createState() => _ShiftExpenseDialogState();
}

class _ShiftExpenseDialogState extends State<_ShiftExpenseDialog> {
  late final List<Map<String, dynamic>> _mainAccounts;
  late final bool _hasHierarchy;
  int? _mainId;
  int? _accId;
  late int? _expBranchId = widget.defaultBranchId;
  final _amtCtrl = TextEditingController();
  final _rsnCtrl = TextEditingController();

  List<Map<String, dynamic>> _subsForMain(int? mId) =>
      widget.accounts.where((a) => a['parent_id'] == mId).toList();

  @override
  void initState() {
    super.initState();
    _mainAccounts = widget.accounts.where((a) => a['parent_id'] == null).toList();
    _hasHierarchy = _mainAccounts.isNotEmpty && widget.accounts.any((a) => a['parent_id'] != null);
    if (_hasHierarchy) {
      _mainId = _mainAccounts.first['id'] as int?;
      final initSubs = _subsForMain(_mainId);
      _accId = initSubs.isNotEmpty ? initSubs.first['id'] as int? : _mainId;
    } else if (widget.accounts.isNotEmpty) {
      _accId = widget.accounts.first['id'] as int?;
    }
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    _rsnCtrl.dispose();
    super.dispose();
  }

  Widget _pickerBox(String label, String text, bool isPlaceholder, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          suffixIcon: const Icon(Icons.search_rounded, size: 20),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13.5,
            color: isPlaceholder ? AppColors.textSecondary : AppColors.textPrimary,
            fontWeight: isPlaceholder ? FontWeight.normal : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentSubs = _hasHierarchy ? _subsForMain(_mainId) : <Map<String, dynamic>>[];
    final chosenMain = _hasHierarchy ? _mainAccounts.where((a) => a['id'] == _mainId).firstOrNull : null;
    final chosenAcc = widget.accounts.where((a) => a['id'] == _accId).firstOrNull;
    final chosenBranch = widget.branches.where((b) => b['id'] == _expBranchId).firstOrNull;

    return AlertDialog(
      title: const Text('مصروف ضمن الوردية', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15.5)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hasHierarchy) ...[
              _pickerBox(
                'القسم الرئيسي *',
                chosenMain?['name']?.toString() ?? 'اختر الرئيسي...',
                chosenMain == null,
                () async {
                  final picked = await widget.pickOption(
                    context,
                    title: 'اختر القسم الرئيسي',
                    items: _mainAccounts,
                    labelOf: (a) => '${a['name'] ?? ''}',
                    selectedId: _mainId,
                  );
                  if (picked != null && mounted) {
                    final nextSubs = _subsForMain(picked);
                    setState(() {
                      _mainId = picked;
                      _accId = nextSubs.isNotEmpty ? nextSubs.first['id'] as int? : picked;
                    });
                  }
                },
              ),
              const SizedBox(height: 10),
              if (currentSubs.isNotEmpty)
                _pickerBox(
                  'بند المصروف (فرعي) *',
                  chosenAcc?['name']?.toString() ?? 'اختر البند الفرعي...',
                  chosenAcc == null,
                  () async {
                    final picked = await widget.pickOption(
                      context,
                      title: 'اختر بند المصروف الفرعي',
                      items: currentSubs,
                      labelOf: (a) => '${a['name'] ?? ''}',
                      selectedId: _accId,
                    );
                    if (picked != null && mounted) setState(() => _accId = picked);
                  },
                )
              else
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'سيتم التسجيل على: ${chosenMain?['name'] ?? ''} (حساب مباشر)',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary),
                  ),
                ),
            ] else
              _pickerBox(
                'بند المصروف *',
                chosenAcc?['name']?.toString() ?? 'اختر البند...',
                chosenAcc == null,
                () async {
                  final picked = await widget.pickOption(
                    context,
                    title: 'اختر بند المصروف',
                    items: widget.accounts,
                    labelOf: (a) => '${a['name'] ?? ''}',
                    selectedId: _accId,
                  );
                  if (picked != null && mounted) setState(() => _accId = picked);
                },
              ),
            if (widget.branches.isNotEmpty) ...[
              const SizedBox(height: 10),
              _pickerBox(
                'الفرع المستفيد',
                chosenBranch?['name']?.toString() ?? 'اختر الفرع...',
                chosenBranch == null,
                () async {
                  final picked = await widget.pickOption(
                    context,
                    title: 'اختر الفرع المستفيد',
                    items: widget.branches,
                    labelOf: (b) => '${b['name'] ?? ''}',
                    selectedId: _expBranchId,
                  );
                  if (picked != null && mounted) setState(() => _expBranchId = picked);
                },
              ),
            ],
            const SizedBox(height: 10),
            AppNumericField(
              controller: _amtCtrl,
              label: 'المبلغ *',
              unit: 'ج.م',
              quickAddValues: const [50, 100, 200],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _rsnCtrl,
              decoration: const InputDecoration(labelText: 'البيان', isDense: true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
            if (_accId == null || amt <= 0) return;
            Navigator.pop(context, {
              'account_id': _accId,
              'parent_account_id': _mainId,
              'amount': _amtCtrl.text.trim(),
              'reason': _rsnCtrl.text.trim(),
              'beneficiary_branch_id': _expBranchId ?? widget.defaultBranchId,
            });
          },
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}
