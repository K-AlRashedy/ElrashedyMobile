import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/fast_quantity_dial_sheet.dart';
import '../../widgets/numeric_keypad_sheet.dart';

class SalesScreen extends StatefulWidget {
  final bool openCreate;
  final int initialTab;
  final int? initialOrderId;

  const SalesScreen({
    super.key,
    this.openCreate = false,
    this.initialTab = 0,
    this.initialOrderId,
  });

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _uuid = const Uuid();
  ApiCancelToken? _salesCancelToken;

  List<Map<String, dynamic>> _salesOrders = [];
  List<Map<String, dynamic>> _nonPosRows = [];
  List<Map<String, dynamic>> _soldProducts = [];
  Map<String, dynamic> _tabCounts = {};
  Map<String, dynamic> _nonPosCounts = {};
  Map<String, dynamic> _kpis = {};

  bool _isLoading = true;
  String? _error;
  String? _catalogError;
  String _searchQuery = '';
  String _nonPosFilter = 'all';
  int? _selectedBranchId;

  static const _tabs = <(String, String)>[
    ('all', 'الكل'),
    ('pending_manager', 'جاهز للتأكيد'),
    ('non_pos', 'فروع بدون POS'),
    ('awaiting_treasury', 'بانتظار الخزينة'),
    ('confirmed', 'المؤكدة'),
    ('discrepancy', 'فروقات / مرفوض'),
    ('draft', 'مسودات'),
  ];

  ApiClient get _api => context.read<ApiClient>();

  bool _isSalesManager(AuthProvider auth) =>
      auth.hasPermission('manage_sales_approval') ||
      auth.hasPermission('review_selling_orders');

  @override
  void initState() {
    super.initState();
    final safeTab = widget.initialTab.clamp(0, _tabs.length - 1);
    _tabController = TabController(
      length: _tabs.length,
      vsync: this,
      initialIndex: safeTab,
    );
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) {
        _loadCurrentTab();
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.wait([_loadCurrentTab(), _loadSoldCatalog()]);
      if (!mounted) return;
      if (widget.initialOrderId != null) {
        await _openOrderById(widget.initialOrderId!);
      } else if (widget.openCreate) {
        await _showSaleFormSheet();
      }
    });
  }

  @override
  void dispose() {
    _salesCancelToken?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadSoldCatalog() async {
    _catalogError = null;
    try {
      final loaded = <Map<String, dynamic>>[];
      int page = 1;
      bool hasNext = true;
      while (hasNext && page <= 10) {
        final res = await _api.get('/api/v1/catalog/products/', queryParams: {
          'is_sold': 'true',
          'page': page,
          'page_size': '100',
        });
        if (res is! Map<String, dynamic>) break;
        final raw = res['results'] as List<dynamic>? ?? [];
        loaded.addAll(raw.whereType<Map<String, dynamic>>());
        hasNext = res['has_next'] == true;
        page++;
      }
      if (mounted) setState(() => _soldProducts = loaded);
    } catch (e) {
      if (mounted) setState(() => _catalogError = e.toString());
    }
  }

  Future<void> _loadCurrentTab() async {
    if (_tabController.index == 2 && _isSalesManager(context.read<AuthProvider>())) {
      await _loadNonPosShifts();
    } else {
      await _loadSales();
    }
  }

  Future<void> _loadSales() async {
    _salesCancelToken?.cancel();
    final token = ApiCancelToken();
    _salesCancelToken = token;

    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final tabKey = _tabs[_tabController.index].$1;
      final params = <String, dynamic>{
        'page_size': '100',
        'tab': tabKey,
      };
      if (_selectedBranchId != null) {
        params['branch_id'] = _selectedBranchId.toString();
      }
      if (_searchQuery.trim().isNotEmpty) {
        params['q'] = _searchQuery.trim();
      }
      final res = await _api.get('/api/v1/sales/', queryParams: params, cancelToken: token);
      if (res is Map<String, dynamic> && mounted) {
        final raw = res['results'] as List<dynamic>? ??
            res['sales'] as List<dynamic>? ??
            [];
        setState(() {
          _salesOrders = raw.whereType<Map<String, dynamic>>().toList();
          _tabCounts = (res['tab_counts'] as Map<String, dynamic>?) ?? _tabCounts;
          _kpis = (res['kpis'] as Map<String, dynamic>?) ?? _kpis;
          _isLoading = false;
        });
      }
    } on ApiException catch (e) {
      if (e.message == 'تم إلغاء الطلب.') return;
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _loadNonPosShifts() async {
    _salesCancelToken?.cancel();
    final token = ApiCancelToken();
    _salesCancelToken = token;

    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final params = <String, dynamic>{'status': _nonPosFilter};
      if (_selectedBranchId != null) {
        params['branch_id'] = _selectedBranchId.toString();
      }
      if (_searchQuery.trim().isNotEmpty) {
        params['q'] = _searchQuery.trim();
      }
      final res = await _api.get('/api/v1/sales/non-pos/', queryParams: params, cancelToken: token);
      if (res is Map<String, dynamic> && mounted) {
        final raw = res['results'] as List<dynamic>? ?? [];
        setState(() {
          _nonPosRows = raw.whereType<Map<String, dynamic>>().toList();
          _nonPosCounts = (res['counts'] as Map<String, dynamic>?) ?? _nonPosCounts;
          _isLoading = false;
        });
      }
    } on ApiException catch (e) {
      if (e.message == 'تم إلغاء الطلب.') return;
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _openOrderById(int orderId) async {
    try {
      final res = await _api.get('/api/v1/sales/$orderId/');
      if (res is Map<String, dynamic> && mounted) {
        await _showOrderDetailSheet(res, preloadedDetail: res);
      }
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _confirmSale(int orderId) async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: 'تأكيد أمر البيع',
      message: 'سيتم خصم كميات المنتجات أو مكوناتها من المخزون واعتماد الأمر نهائياً. هل تريد المتابعة؟',
      confirmLabel: 'تأكيد واعتماد',
    );
    if (!confirm) return;

    try {
      await _api.post('/api/v1/sales/$orderId/confirm/', idempotencyKey: _uuid.v4(), body: const {});
      if (mounted) {
        AppFeedback.showSuccess(context, 'تم تأكيد واعتماد أمر البيع بنجاح');
        await _loadCurrentTab();
      }
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _deleteSale(int orderId) async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: 'حذف أمر البيع المسودة',
      message: 'هل أنت متأكد من حذف هذا الأمر؟ لا يمكن التراجع عن هذه الخطوة.',
      confirmLabel: 'حذف',
      isDestructive: true,
    );
    if (!confirm) return;

    try {
      await _api.post('/api/v1/sales/$orderId/delete/', idempotencyKey: _uuid.v4(), body: const {});
      if (mounted) {
        AppFeedback.showSuccess(context, 'تم حذف أمر البيع المسودة بنجاح');
        await _loadCurrentTab();
      }
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Color _workflowColor(String status) {
    switch (status) {
      case 'confirmed':
        return AppColors.success;
      case 'discrepancy':
        return AppColors.warning;
      case 'pending_manager':
        return AppColors.info;
      case 'awaiting_sales_entry':
        return AppColors.accentPurple;
      case 'rejected':
        return AppColors.error;
      case 'awaiting_treasury':
      case 'draft':
      default:
        return AppColors.warning;
    }
  }

  Future<void> _showManualShiftEntrySheet({
    required Map<String, dynamic> cashIn,
    Map<String, dynamic>? salesOrder,
  }) async {
    final cashInId = cashIn['id'] as int;
    final cashInDone = cashIn['is_done'] == true;
    final realAmount = double.tryParse((cashIn['real_amount'] ?? '0').toString()) ?? 0.0;
    final initialSales = salesOrder?['declared_sales_total']?.toString() ??
        cashIn['total_amount']?.toString() ??
        '0';
    final salesCtrl = TextEditingController(text: initialSales);
    final notesCtrl = TextEditingController(text: salesOrder?['manager_notes']?.toString() ?? '');
    bool submitting = false;
    String? inlineError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final declared = double.tryParse(salesCtrl.text.trim());
          final diff = declared == null ? null : ((realAmount - declared) * 100).round() / 100;

          Future<void> submit({required bool confirm}) async {
            final parsed = double.tryParse(salesCtrl.text.trim());
            if (parsed == null || parsed < 0) {
              setSheetState(() => inlineError = 'أدخل رقم مبيعات صحيحاً.');
              return;
            }
            if (confirm && diff != null && diff.abs() > 0.001 && notesCtrl.text.trim().isEmpty) {
              setSheetState(() => inlineError = 'يوجد فرق بين المبيعات والتوريد؛ يرجى كتابة ملاحظة توضيحية.');
              return;
            }
            setSheetState(() {
              submitting = true;
              inlineError = null;
            });
            try {
              await _api.post(
                '/api/v1/sales/manual-shift/$cashInId/declare/',
                idempotencyKey: _uuid.v4(),
                body: {
                  'declared_sales_total': parsed.toStringAsFixed(2),
                  'manager_notes': notesCtrl.text.trim(),
                  'confirm': confirm,
                },
              );
              if (!mounted) return;
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              AppFeedback.showSuccess(
                context,
                confirm ? 'تم تسجيل وتأكيد مبيعات الوردية بنجاح.' : 'تم حفظ رقم مبيعات الوردية.',
              );
              unawaited(context.read<AuthProvider>().refreshUnreadNotifications());
              await _loadCurrentTab();
            } catch (e) {
              if (ctx.mounted) {
                setSheetState(() {
                  submitting = false;
                  inlineError = e.toString();
                });
              }
            }
          }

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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'تسجيل مبيعات وردية #${cashIn['id']} • ${cashIn['branch_name'] ?? ''}',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 16.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                      ],
                    ),
                    Text(
                      '${cashIn['date'] ?? ''} • ${cashIn['shift_display'] ?? ''} • الكاشير: ${cashIn['cashier_name'] ?? '—'}',
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    AppInlineError(message: inlineError),
                    if (!cashInDone)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.warningSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'تنبيه: لم يقبل محاسب الخزينة أمر التوريد بعد. يمكنك حفظ الرقم الآن وسيُفعّل التأكيد النهائي بعد اعتماد الخزينة.',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warning),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('توريد الخزينة الفعلي:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                          Text('${cashIn['real_amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.primary)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: salesCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setSheetState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'إجمالي مبيعات الفرع الفعلي (ج.م) *',
                        prefixIcon: Icon(Icons.calculate_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (diff != null)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: diff.abs() < 0.005
                              ? AppColors.successSoft
                              : (diff > 0 ? AppColors.infoSoft : AppColors.dangerSoft),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          diff.abs() < 0.005
                              ? 'مطابق تماماً لتوريد الخزينة (0.00 ج.م)'
                              : (diff > 0
                                  ? 'فائض بالتوريد عن المبيعات: +${diff.toStringAsFixed(2)} ج.م'
                                  : 'عجز بالتوريد عن المبيعات: ${diff.toStringAsFixed(2)} ج.م'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: diff.abs() < 0.005
                                ? AppColors.success
                                : (diff > 0 ? AppColors.info : AppColors.error),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات مدير المبيعات (إلزامي عند وجود فرق)',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: submitting ? null : () => submit(confirm: false),
                            child: const Text('حفظ الرقم فقط'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: (submitting || !cashInDone) ? null : () => submit(confirm: true),
                            child: submitting
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Text('تسجيل وتأكيد نهائي'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    salesCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _showOrderDetailSheet(
    Map<String, dynamic> summaryOrder, {
    Map<String, dynamic>? preloadedDetail,
  }) async {
    Map<String, dynamic> order = preloadedDetail ?? summaryOrder;
    bool loadingDetail = preloadedDetail == null;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          if (loadingDetail) {
            loadingDetail = false;
            unawaited(() async {
              try {
                final fresh = await _api.get('/api/v1/sales/${summaryOrder['id']}/');
                if (fresh is Map<String, dynamic> && ctx.mounted) {
                  setSheetState(() => order = fresh);
                }
              } catch (_) {}
            }());
          }

          final auth = context.read<AuthProvider>();
          final isSalesMgr = _isSalesManager(auth);
          final source = order['source']?.toString() ?? 'manual';
          final workflowStatus = order['workflow_status']?.toString() ?? 'draft';
          final isShiftOrder = source == 'pos_shift' || source == 'manual_shift';
          final isFinalized = workflowStatus == 'confirmed' || workflowStatus == 'discrepancy';
          final cashInDone = order['cash_in_done'] == true;
          final rec = order['reconciliation'] as Map<String, dynamic>?;
          final items = (order['items'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>().toList();
          final paidTickets = (rec?['paid_tickets'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>().toList();
          final stepper = (rec?['stepper'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>().toList();
          final varianceState = rec?['variance_state']?.toString() ?? '';
          final varianceStr = order['variance_amount']?.toString() ?? '0.00';
          final varianceNum = double.tryParse(varianceStr) ?? 0.0;
          final hasVariance = varianceNum.abs() > 0.001;

          Future<void> managerConfirm() async {
            final noteCtrl = TextEditingController(text: order['manager_notes']?.toString() ?? '');
            String? err;
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (dCtx) => StatefulBuilder(
                builder: (dCtx, setDState) => AlertDialog(
                  title: Text('تأكيد أمر بيع #${order['id']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hasVariance)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(color: AppColors.warningSoft, borderRadius: BorderRadius.circular(10)),
                          child: Text(
                            'يوجد فرق مطابقة بقيمة $varianceStr ج.م — يرجى كتابة ملاحظة توضيحية.',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.warning),
                          ),
                        ),
                      if (err != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(err!, style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.error)),
                        ),
                      TextField(
                        controller: noteCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: hasVariance ? 'سبب الفرق (إلزامي)' : 'ملاحظات (اختياري)',
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('إلغاء')),
                    FilledButton(
                      onPressed: () {
                        if (hasVariance && noteCtrl.text.trim().isEmpty) {
                          setDState(() => err = 'يرجى كتابة سبب الفرق أولاً.');
                          return;
                        }
                        Navigator.pop(dCtx, true);
                      },
                      child: const Text('تأكيد نهائي'),
                    ),
                  ],
                ),
              ),
            );
            final noteText = noteCtrl.text.trim();
            noteCtrl.dispose();
            if (ok != true) return;
            try {
              await _api.post(
                '/api/v1/sales/${order['id']}/manager-confirm/',
                idempotencyKey: _uuid.v4(),
                body: {'manager_notes': noteText},
              );
              if (!mounted) return;
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              AppFeedback.showSuccess(context, 'تم تأكيد ومطابقة أمر البيع بنجاح.');
              unawaited(context.read<AuthProvider>().refreshUnreadNotifications());
              await _loadCurrentTab();
            } catch (e) {
              if (mounted) AppFeedback.showError(context, e.toString());
            }
          }

          Future<void> managerReject() async {
            final reasonCtrl = TextEditingController();
            String? err;
            final ok = await showDialog<bool>(
              context: ctx,
              builder: (dCtx) => StatefulBuilder(
                builder: (dCtx, setDState) => AlertDialog(
                  title: const Text('رفض / إعادة للمراجعة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (err != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(err!, style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.error)),
                        ),
                      TextField(
                        controller: reasonCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(labelText: 'سبب الرفض (إلزامي)'),
                      ),
                    ],
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('إلغاء')),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: AppColors.error),
                      onPressed: () {
                        if (reasonCtrl.text.trim().isEmpty) {
                          setDState(() => err = 'يرجى كتابة سبب الرفض.');
                          return;
                        }
                        Navigator.pop(dCtx, true);
                      },
                      child: const Text('تسجيل الرفض'),
                    ),
                  ],
                ),
              ),
            );
            final reasonText = reasonCtrl.text.trim();
            reasonCtrl.dispose();
            if (ok != true) return;
            try {
              await _api.post(
                '/api/v1/sales/${order['id']}/manager-reject/',
                idempotencyKey: _uuid.v4(),
                body: {'manager_notes': reasonText},
              );
              if (!mounted) return;
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              AppFeedback.showSuccess(context, 'تم تسجيل الرفض وإرسال إشعار للإدارة.');
              unawaited(context.read<AuthProvider>().refreshUnreadNotifications());
              await _loadCurrentTab();
            } catch (e) {
              if (mounted) AppFeedback.showError(context, e.toString());
            }
          }

          return Container(
            height: MediaQuery.of(ctx).size.height * 0.88,
            padding: const EdgeInsets.all(20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('أمر بيع #${order['id']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.bold)),
                          Text(
                            '${order['branch_name'] ?? ''} • ${order['source_display'] ?? ''}',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    AppStatusBadge(
                      label: order['workflow_status_display']?.toString() ?? (order['is_saved'] == true ? 'معتمد' : 'مسودة'),
                      color: _workflowColor(workflowStatus),
                    ),
                    IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView(
                    children: [
                      if (stepper.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('مسار الاعتماد المزدوج', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(height: 8),
                              for (final st in stepper)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    children: [
                                      Icon(
                                        st['status'] == 'done'
                                            ? Icons.check_circle_rounded
                                            : (st['status'] == 'rejected'
                                                ? Icons.cancel_rounded
                                                : (st['status'] == 'active' ? Icons.pending_rounded : Icons.radio_button_unchecked_rounded)),
                                        size: 18,
                                        color: st['status'] == 'done'
                                            ? AppColors.success
                                            : (st['status'] == 'rejected'
                                                ? AppColors.error
                                                : (st['status'] == 'active' ? AppColors.info : AppColors.textMuted)),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${st['title']} — ${st['actor']}',
                                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (isShiftOrder) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _metricBox(
                                'مبيعات الأمر',
                                rec?['sales_total'] != null ? '${rec!['sales_total']} ج.م' : 'بانتظار الإدخال',
                                AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _metricBox(
                                'توريد الخزينة',
                                order['treasury_amount'] != null ? '${order['treasury_amount']} ج.م' : '—',
                                AppColors.info,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _metricBox(
                                'الفرق',
                                rec?['variance'] != null ? '${rec!['variance']} ج.م' : '—',
                                varianceState == 'match'
                                    ? AppColors.success
                                    : (varianceState == 'deficit' ? AppColors.error : AppColors.warning),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (order['manager_notes'] != null && order['manager_notes'].toString().trim().isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.warningSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'ملاحظات مدير المبيعات:\n${order['manager_notes']}',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (items.isNotEmpty) ...[
                        const Text('الأصناف المباعة', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 6),
                        for (final line in items)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(line['product']?['name']?.toString() ?? line['product_name']?.toString() ?? '', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                                      Text('${line['quantity']} × ${line['price']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ),
                                Text('${line['total']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: AppColors.primary)),
                              ],
                            ),
                          ),
                      ],
                      if (paidTickets.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text('فواتير نقطة البيع (${paidTickets.length})', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                        const SizedBox(height: 6),
                        for (final t in paidTickets)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(10)),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '#${t['sale_id']} • ${t['order_type_display']} • ${t['payment_display']}',
                                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Text('${t['total']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: AppColors.primary)),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                const Divider(height: 18),
                if (isShiftOrder && isSalesMgr && !isFinalized) ...[
                  if (!cashInDone)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'بانتظار اعتماد الخزينة لأمر التوريد #${order['cash_in_id']} قبل التأكيد النهائي.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.warning),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (source == 'manual_shift' && rec?['cash_in'] is Map<String, dynamic>)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.edit_note_rounded, size: 18),
                          label: const Text('تسجيل/تعديل المبيعات'),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _showManualShiftEntrySheet(
                              cashIn: rec!['cash_in'] as Map<String, dynamic>,
                              salesOrder: order,
                            );
                          },
                        ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                        icon: const Icon(Icons.block_rounded, size: 18),
                        label: const Text('رفض / مراجعة'),
                        onPressed: managerReject,
                      ),
                      if (cashInDone && (source != 'manual_shift' || order['declared_sales_total'] != null))
                        FilledButton.icon(
                          icon: const Icon(Icons.verified_rounded, size: 18),
                          label: const Text('تأكيد واعتماد نهائي'),
                          onPressed: managerConfirm,
                        ),
                    ],
                  ),
                ] else if (!isShiftOrder && order['is_saved'] != true) ...[
                  Row(
                    children: [
                      IconButton(
                        style: IconButton.styleFrom(backgroundColor: AppColors.dangerSoft),
                        icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                        tooltip: 'حذف المسودة',
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _deleteSale(order['id'] as int);
                        },
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('تعديل'),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _showSaleFormSheet(existing: order);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                          label: const Text('اعتماد'),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _confirmSale(order['id'] as int);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _metricBox(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Cairo', fontSize: 13.5, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  Future<void> _showSaleFormSheet({Map<String, dynamic>? existing}) async {
    if (_soldProducts.isEmpty) await _loadSoldCatalog();
    if (!mounted) return;

    final isEdit = existing != null;
    final auth = context.read<AuthProvider>();
    final branches = auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches;
    int? selectedBranch = isEdit
        ? (existing['branch_id'] as int?)
        : (_selectedBranchId ?? (branches.isNotEmpty ? branches.first.id : null));

    final cart = <int, double>{};
    final wholesaleMap = <int, bool>{};
    if (isEdit) {
      final rawItems = (existing['items'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>();
      for (final item in rawItems) {
        final pid = item['product_id'] as int?;
        final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
        if (pid != null && qty > 0) {
          cart[pid] = qty;
          wholesaleMap[pid] = item['is_wholesale'] == true;
        }
      }
    }

    final cashController = TextEditingController(text: isEdit ? (existing['cash'] ?? '0').toString() : '0');
    String prodQuery = '';
    bool isSubmitting = false;
    String? formError = _catalogError;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final visibleProducts = _soldProducts.where((p) {
            if (prodQuery.isEmpty) return true;
            return (p['name']?.toString() ?? '').toLowerCase().contains(prodQuery.toLowerCase());
          }).toList();

          double calcTotal() {
            double total = double.tryParse(cashController.text.trim()) ?? 0.0;
            for (final entry in cart.entries) {
              if (entry.value <= 0) continue;
              final p = _soldProducts.where((x) => x['id'] == entry.key).firstOrNull;
              if (p == null) continue;
              final useW = wholesaleMap[entry.key] == true;
              final price = double.tryParse((useW ? (p['wholesale_price'] ?? p['selling_price'] ?? 0) : (p['selling_price'] ?? p['price'] ?? 0)).toString()) ?? 0;
              total += price * entry.value;
            }
            return total;
          }

          Future<void> submitOrder(String action) async {
            if (selectedBranch == null) {
              setSheetState(() => formError = 'يرجى اختيار الفرع.');
              return;
            }
            final cashText = cashController.text.trim();
            final cashVal = cashText.isEmpty ? 0.0 : double.tryParse(cashText);
            if (cashVal == null || cashVal < 0) {
              setSheetState(() => formError = 'أدخل قيمة نقدية إضافية صالحة.');
              return;
            }
            setSheetState(() { isSubmitting = true; formError = null; });
            final items = cart.entries
                .where((e) => e.value > 0)
                .map((e) => {
                      'product_id': e.key,
                      'quantity': e.value,
                      'is_wholesale': wholesaleMap[e.key] == true,
                    })
                .toList();
            final payload = {
              'branch_id': selectedBranch,
              'items': items,
              'cash': cashVal,
              if (!isEdit) 'action': action,
            };
            bool updatedFirst = false;
            try {
              if (isEdit) {
                await _api.post('/api/v1/sales/${existing['id']}/update/', idempotencyKey: _uuid.v4(), body: payload);
                updatedFirst = true;
                if (action == 'confirm') {
                  await _api.post('/api/v1/sales/${existing['id']}/confirm/', idempotencyKey: _uuid.v4(), body: const {});
                }
              } else {
                await _api.post('/api/v1/sales/create/', idempotencyKey: _uuid.v4(), body: payload);
              }
              if (!mounted) return;
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              AppFeedback.showSuccess(
                context,
                action == 'confirm' ? 'تم حفظ واعتماد أمر البيع بنجاح' : 'تم حفظ أمر البيع كمسودة بنجاح',
              );
              await _loadCurrentTab();
            } catch (e) {
              if (updatedFirst) _loadCurrentTab();
              if (ctx.mounted) {
                setSheetState(() { isSubmitting = false; formError = e.toString(); });
              }
            }
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: Container(
              height: MediaQuery.of(ctx).size.height * 0.90,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEdit ? 'تعديل أمر بيع #${existing['id']}' : 'إنشاء أمر بيع جديد',
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(sheetCtx)),
                    ],
                  ),
                  AppInlineError(message: formError),
                  if (branches.isNotEmpty)
                    DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: branches.any((b) => b.id == selectedBranch) ? selectedBranch : branches.first.id,
                      decoration: const InputDecoration(labelText: 'فرع البيع *', isDense: true),
                      items: branches.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name, style: const TextStyle(fontFamily: 'Cairo')))).toList(),
                      onChanged: (val) => setSheetState(() => selectedBranch = val),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(hintText: 'ابحث عن صنف بيع...', prefixIcon: Icon(Icons.search_rounded), isDense: true),
                    onChanged: (val) => setSheetState(() => prodQuery = val),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: visibleProducts.isEmpty
                        ? const AppEmptyView(message: 'لا توجد أصناف بيع مطابقة.')
                        : ListView.separated(
                            itemCount: visibleProducts.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (c, idx) {
                              final p = visibleProducts[idx];
                              final pid = p['id'] as int;
                              final qty = cart[pid] ?? 0;
                              final canWholesale = p['is_wholesale'] == true;
                              final useWholesale = wholesaleMap[pid] == true;
                              final displayPrice = useWholesale
                                  ? (p['wholesale_price'] ?? p['selling_price'] ?? 0)
                                  : (p['selling_price'] ?? p['price'] ?? 0);

                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: qty > 0 ? AppColors.primarySoft : AppColors.surfaceMuted,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: qty > 0 ? AppColors.primary.withValues(alpha: 0.4) : AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${p['name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13.5)),
                                          const SizedBox(height: 2),
                                          Wrap(
                                            spacing: 6,
                                            crossAxisAlignment: WrapCrossAlignment.center,
                                            children: [
                                              Text('$displayPrice ج.م / ${p['unit'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: AppColors.textSecondary)),
                                              if (canWholesale)
                                                InkWell(
                                                  onTap: () => setSheetState(() => wholesaleMap[pid] = !useWholesale),
                                                  child: AppStatusBadge(
                                                    label: useWholesale ? 'سعر جملة' : 'قطاعي',
                                                    color: useWholesale ? AppColors.info : AppColors.primary,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline_rounded, size: 22),
                                      onPressed: qty > 0
                                          ? () => setSheetState(() {
                                                if (qty <= 1) {
                                                  cart.remove(pid);
                                                } else {
                                                  cart[pid] = qty - 1;
                                                }
                                              })
                                          : null,
                                    ),
                                    InkWell(
                                      onTap: () async {
                                        final val = await FastQuantityDialSheet.show(
                                          ctx,
                                          title: '${p['name']}',
                                          unit: '${p['unit'] ?? 'وحدة'}',
                                          initialValue: qty > 0 ? qty : 1,
                                          allowZero: true,
                                        );
                                        if (val != null) {
                                          setSheetState(() {
                                            if (val <= 0) {
                                              cart.remove(pid);
                                            } else {
                                              cart[pid] = val;
                                            }
                                          });
                                        }
                                      },
                                      child: Container(
                                        constraints: const BoxConstraints(minWidth: 42),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppColors.border),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          AppNumericKeypadSheet.formatNumber(qty),
                                          style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline_rounded, size: 22, color: AppColors.primary),
                                      onPressed: () => setSheetState(() => cart[pid] = qty + 1),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 10),
                  AppNumericField(
                    controller: cashController,
                    label: 'نقدية إضافية محصلة',
                    unit: 'ج.م',
                    quickAddValues: const [50, 100, 500],
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('إجمالي الأمر التقديري:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 13)),
                        Text('${calcTotal().toStringAsFixed(2)} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.primaryDark)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSubmitting || cart.values.every((v) => v <= 0) ? null : () => submitOrder('draft'),
                          child: const Text('حفظ كمسودة'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: isSubmitting || cart.values.every((v) => v <= 0) ? null : () => submitOrder('confirm'),
                          child: isSubmitting
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                              : const Text('اعتماد مباشر'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    cashController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canCreate = auth.allowsAny(const ['sell', 'mobile_app_download']);
    final isSalesMgr = _isSalesManager(auth);
    final branches = auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches;
    final showNonPosTab = _tabController.index == 2 && isSalesMgr;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('أوامر البيع واعتماد الفروع'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          labelStyle: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12.5),
          tabs: [
            for (final (key, label) in _tabs)
              Tab(
                text: _tabCounts[key] != null ? '$label (${_tabCounts[key]})' : label,
              ),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), tooltip: 'تحديث', onPressed: _loadCurrentTab),
        ],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('أمر بيع جديد', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
              onPressed: () => _showSaleFormSheet(),
            )
          : null,
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'ابحث برقم الأمر أو الفرع أو الكاشير...',
                    prefixIcon: Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
                    isDense: true,
                  ),
                  onChanged: (val) {
                    _searchQuery = val;
                    _loadCurrentTab();
                  },
                ),
                if (branches.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int?>(
                    isExpanded: true,
                    initialValue: branches.any((b) => b.id == _selectedBranchId) ? _selectedBranchId : null,
                    decoration: const InputDecoration(labelText: 'تصفية حسب الفرع', isDense: true),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('كل الفروع', style: TextStyle(fontFamily: 'Cairo'))),
                      ...branches.map((b) => DropdownMenuItem<int?>(value: b.id, child: Text(b.name, style: const TextStyle(fontFamily: 'Cairo')))),
                    ],
                    onChanged: (val) {
                      setState(() => _selectedBranchId = val);
                      _loadCurrentTab();
                    },
                  ),
                ],
                if (showNonPosTab) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (key, label) in const [
                          ('all', 'الكل'),
                          ('needs_entry', 'تحتاج إدخال'),
                          ('pending_confirm', 'بانتظار التأكيد'),
                          ('awaiting_treasury', 'بانتظار الخزينة'),
                          ('confirmed', 'مؤكدة'),
                        ]) ...[
                          FilterChip(
                            selected: _nonPosFilter == key,
                            label: Text(
                              _nonPosCounts[key] != null ? '$label (${_nonPosCounts[key]})' : label,
                              style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                            onSelected: (_) {
                              setState(() => _nonPosFilter = key);
                              _loadNonPosShifts();
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _isLoading
                ? const AppLoadingView(message: 'جاري تحميل أوامر البيع...')
                : _error != null
                    ? AppErrorView(message: _error!, onRetry: _loadCurrentTab)
                    : showNonPosTab
                        ? _buildNonPosList()
                        : _buildOrdersList(canCreate),
          ),
        ],
      ),
    );
  }

  Widget _buildNonPosList() {
    if (_nonPosRows.isEmpty) {
      return const AppEmptyView(title: 'لا توجد ورديات فروع بدون POS مطابقة');
    }
    return RefreshIndicator(
      onRefresh: _loadNonPosShifts,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        itemCount: _nonPosRows.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final row = _nonPosRows[i];
          final ci = (row['cash_in'] as Map<String, dynamic>?) ?? {};
          final order = row['sales_order'] as Map<String, dynamic>?;
          final ciDone = ci['is_done'] == true;
          final isFinalized = order != null &&
              (order['workflow_status'] == 'confirmed' || order['workflow_status'] == 'discrepancy');
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'توريد #${ci['id']} • ${ci['branch_name'] ?? ''}',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold),
                      ),
                    ),
                    AppStatusBadge(
                      label: ciDone ? 'الخزينة: معتمد' : 'الخزينة: معلق',
                      color: ciDone ? AppColors.success : AppColors.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${ci['date'] ?? ''} • ${ci['shift_display'] ?? ''} • الكاشير: ${ci['cashier_name'] ?? '—'}',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('توريد الخزينة: ${ci['real_amount']} ج.م', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold, color: AppColors.info)),
                    Text(
                      order?['declared_sales_total'] != null ? 'المبيعات: ${order!['declared_sales_total']} ج.م' : 'لم يُسجل رقم المبيعات',
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (isFinalized)
                  OutlinedButton(
                    onPressed: () => _showOrderDetailSheet(order),
                    child: const Text('عرض تفاصيل المطابقة'),
                  )
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('تسجيل / تأكيد المبيعات'),
                    onPressed: () => _showManualShiftEntrySheet(cashIn: ci, salesOrder: order),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildOrdersList(bool canCreate) {
    if (_salesOrders.isEmpty) {
      return AppEmptyView(
        title: 'لا توجد أوامر بيع مطابقة',
        actionLabel: canCreate ? 'إنشاء أمر بيع' : null,
        onAction: canCreate ? () => _showSaleFormSheet() : null,
      );
    }
    return RefreshIndicator(
      onRefresh: _loadSales,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        itemCount: _salesOrders.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final order = _salesOrders[i];
          final workflowStatus = order['workflow_status']?.toString() ?? 'draft';
          final cashInDone = order['cash_in_done'] == true;
          final hasCashIn = order['cash_in_id'] != null;
          final statusColor = _workflowColor(workflowStatus);
          final salesValue = order['declared_sales_total'] ?? order['total'];

          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _showOrderDetailSheet(order),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'أمر بيع #${order['id']} • ${order['branch_name'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        salesValue != null ? '$salesValue ج.م' : 'بانتظار الإدخال',
                        style: const TextStyle(fontFamily: 'Cairo', fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.primary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${order['source_display'] ?? ''} • ${order['operational_date'] ?? order['date'] ?? ''}${order['shift_display'] != null && order['shift_display'].toString().isNotEmpty ? ' • ${order['shift_display']}' : ''}',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (hasCashIn)
                        AppStatusBadge(
                          label: cashInDone ? 'الخزينة: معتمد' : 'الخزينة: معلق',
                          color: cashInDone ? AppColors.success : AppColors.warning,
                        ),
                      AppStatusBadge(
                        label: order['workflow_status_display']?.toString() ?? '',
                        color: statusColor,
                      ),
                      if (hasCashIn && order['variance_amount'] != null && (double.tryParse(order['variance_amount'].toString()) ?? 0).abs() > 0.001)
                        AppStatusBadge(
                          label: 'فرق: ${order['variance_amount']} ج.م',
                          color: (double.tryParse(order['variance_amount'].toString()) ?? 0) < 0 ? AppColors.error : AppColors.info,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
