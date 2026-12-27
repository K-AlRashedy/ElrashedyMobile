import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../models/branch_model.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../../widgets/fast_quantity_dial_sheet.dart';
import '../../widgets/numeric_keypad_sheet.dart';

class ManufacturingScreen extends StatefulWidget {
  final bool openCreate;

  const ManufacturingScreen({super.key, this.openCreate = false});

  @override
  State<ManufacturingScreen> createState() => _ManufacturingScreenState();
}

class _ManufacturingScreenState extends State<ManufacturingScreen> {
  final _uuid = const Uuid();
  bool _isLoading = true;
  String? _error;
  String? _productsError;

  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _products = [];
  int? _selectedBranchFilter;
  String _selectedStatusFilter = 'all';

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.wait([_loadData(), _loadProductionProducts()]);
      if (widget.openCreate && mounted) _showManufacturingFormSheet();
    });
  }

  List<Map<String, dynamic>> _mapList(dynamic raw) {
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    return [];
  }

  Future<void> _loadProductionProducts() async {
    _productsError = null;
    try {
      final loaded = <Map<String, dynamic>>[];
      int page = 1;
      bool hasNext = true;
      while (hasNext && page <= 10) {
        final res = await _api.get('/api/v1/catalog/products/', queryParams: {
          'is_production': 'true',
          'page': page,
          'page_size': '100',
        });
        if (res is! Map<String, dynamic>) break;
        loaded.addAll(_mapList(res['results']));
        hasNext = res['has_next'] == true;
        page++;
      }
      if (mounted) setState(() => _products = loaded);
    } catch (e) {
      if (mounted) setState(() => _productsError = e.toString());
    }
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/api/v1/manufacturing/', queryParams: {
        'page_size': '100',
        if (_selectedBranchFilter != null) 'branch_id': _selectedBranchFilter.toString(),
        if (_selectedStatusFilter != 'all') 'status': _selectedStatusFilter,
      });
      if (res is Map<String, dynamic> && mounted) {
        setState(() {
          _orders = _mapList(res['results']);
          _isLoading = false;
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

  Future<void> _confirmDraftOrder(int id) async {
    try {
      await _api.post('/api/v1/manufacturing/$id/confirm/', idempotencyKey: _uuid.v4(), body: const {});
      if (!mounted) return;
      AppFeedback.showSuccess(context, 'تم اعتماد أمر التشغيل وترحيل المخزون بنجاح');
      await _loadData();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<void> _deleteOrder(int id) async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: 'حذف أمر التصنيع وعكس المخزون',
      message: 'سيتم عكس الكميات المنتجة وإعادة المواد الخام المستهلكة إلى المخزن. هل أنت متأكد؟',
      confirmLabel: 'حذف وعكس المخزون',
      isDestructive: true,
    );
    if (!confirm || !mounted) return;
    try {
      await _api.post('/api/v1/manufacturing/$id/delete/', idempotencyKey: _uuid.v4(), body: const {});
      if (!mounted) return;
      AppFeedback.showSuccess(context, 'تم حذف أمر التصنيع وعكس حركات المخزون بنجاح');
      await _loadData();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    }
  }

  Future<Map<String, dynamic>?> _pickProductDialog(BuildContext parentCtx, int? currentId) {
    final searchCtrl = TextEditingController();
    return showModalBottomSheet<Map<String, dynamic>>(
      context: parentCtx,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = _products.where((p) {
            if (q.isEmpty) return true;
            return (p['name'] ?? '').toString().toLowerCase().contains(q) || '${p['id']}'.contains(q);
          }).toList();
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('اختر منتج التصنيع (BOM)', style: TextStyle(fontFamily: 'Cairo', fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
                TextField(
                  controller: searchCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'ابحث باسم المنتج أو رقمه...',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                  onChanged: (_) => setModalState(() {}),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(child: Text('لا توجد أصناف مطابقة للبحث.', style: TextStyle(fontFamily: 'Cairo', color: AppColors.textMuted)))
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final p = filtered[i];
                            final selected = p['id'] == currentId;
                            return ListTile(
                              selected: selected,
                              leading: CircleAvatar(
                                backgroundColor: selected ? AppColors.primary : AppColors.primaryLight,
                                child: Icon(Icons.precision_manufacturing_outlined, color: selected ? Colors.white : AppColors.primary, size: 18),
                              ),
                              title: Text('${p['name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                              subtitle: Text('الوحدة: ${p['unit'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                              trailing: selected ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
                              onTap: () => Navigator.pop(ctx, p),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(searchCtrl.dispose);
  }

  Future<String?> _showMaterialRequestDialog(
    BuildContext context, {
    required int branchId,
    required List<Map<String, dynamic>> items,
    required List<Map<String, dynamic>> shortages,
    required List<Map<String, dynamic>> warehouses,
  }) {
    final api = _api;
    int? warehouseId = warehouses.length == 1 ? warehouses.single['id'] as int : null;
    final quantities = <int, double>{
      for (final material in shortages)
        material['component_id'] as int: ((material['request_quantity'] ?? material['planned_quantity']) as num).toDouble(),
    };
    final selected = quantities.keys.toSet();
    String? requestKey;
    String? error;
    bool saving = false;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> save() async {
            if (saving || warehouseId == null || selected.isEmpty) return;
            setDialogState(() {
              saving = true;
              error = null;
            });
            try {
              final response = await api.post(
                '/api/v1/manufacturing/material-request-draft/',
                idempotencyKey: requestKey ??= _uuid.v4(),
                body: {
                  'branch_id': branchId,
                  'items': items,
                  'warehouse_id': warehouseId,
                  'materials': [
                    for (final id in quantities.keys)
                      if (selected.contains(id))
                        {
                          'product_id': id,
                          'quantity': AppNumericKeypadSheet.formatNumber(quantities[id]!),
                        },
                  ],
                },
              );
              if (response is! Map<String, dynamic> || response['ok'] != true || response['draft_id'] == null) {
                throw ApiException('تعذر إنشاء مسودة طلب الخامات.');
              }
              if (ctx.mounted) Navigator.pop(dialogContext, response['draft_id'].toString());
            } catch (e) {
              if (ctx.mounted) {
                setDialogState(() {
                  saving = false;
                  error = e.toString();
                });
              }
            }
          }

          return PopScope(
            canPop: !saving,
            child: AlertDialog(
              scrollable: true,
              title: const Text('إنشاء مسودة طلب خامات'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('اختر المخزن المصدر والخامات التي تريد طلبها.'),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: warehouseId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'المخزن المصدر'),
                      items: warehouses.map((warehouse) => DropdownMenuItem<int>(
                        value: warehouse['id'] as int,
                        child: Text('${warehouse['name']}', overflow: TextOverflow.ellipsis),
                      )).toList(),
                      onChanged: saving ? null : (value) => setDialogState(() {
                        warehouseId = value;
                        requestKey = null;
                        error = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    for (final material in shortages) ...[
                      const Divider(height: 1),
                      Row(
                        children: [
                          Expanded(
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text('${material['name']}'),
                              subtitle: Text('للطلب: ${material['request_quantity'] ?? material['planned_quantity']} · متاح: ${material['available_quantity']} ${material['unit'] ?? ''}'),
                              value: selected.contains(material['component_id']),
                              onChanged: saving ? null : (checked) => setDialogState(() {
                                final id = material['component_id'] as int;
                                if (checked == true) {
                                  selected.add(id);
                                } else {
                                  selected.remove(id);
                                }
                                requestKey = null;
                                error = null;
                              }),
                            ),
                          ),
                          OutlinedButton(
                            onPressed: saving || !selected.contains(material['component_id']) ? null : () async {
                              final id = material['component_id'] as int;
                              final value = await FastQuantityDialSheet.show(
                                ctx,
                                title: '${material['name']}',
                                unit: '${material['unit'] ?? 'وحدة'}',
                                initialValue: quantities[id]!,
                              );
                              if (!ctx.mounted || value == null || !value.isFinite || value <= 0) return;
                              final shortage = ((material['request_quantity'] ?? material['planned_quantity']) as num).toDouble();
                              if (value > shortage) {
                                setDialogState(() => error = 'الكمية المطلوبة لا يمكن أن تتجاوز احتياج الإنتاج.');
                                return;
                              }
                              if (double.parse(value.toStringAsFixed(3)) != value) {
                                setDialogState(() => error = 'الحد الأقصى لدقة الكمية ثلاثة أرقام عشرية.');
                                return;
                              }
                              setDialogState(() {
                                quantities[id] = value;
                                requestKey = null;
                                error = null;
                              });
                            },
                            child: Text(AppNumericKeypadSheet.formatNumber(quantities[material['component_id']]!)),
                          ),
                        ],
                      ),
                    ],
                    AppInlineError(message: error),
                    if (saving) const LinearProgressIndicator(),
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: saving ? null : () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
                FilledButton(
                  onPressed: saving || warehouseId == null || selected.isEmpty ? null : save,
                  child: const Text('حفظ مسودة الطلب'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showManufacturingFormSheet({
    Map<String, dynamic>? existing,
    Map<String, dynamic>? componentSeed,
    int? seedBranchId,
  }) async {
    if (_products.isEmpty) await _loadProductionProducts();
    if (!mounted) return;

    final isEdit = existing != null;
    final existingStatus = (existing?['status'] ?? 'confirmed').toString();
    final isDraftEdit = isEdit && existingStatus == 'draft';
    final auth = context.read<AuthProvider>();
    final baseBranches = auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches;
    final branches = [...baseBranches];
    try {
      final response = await _api.get('/api/v1/manufacturing/section-suggestions/');
      if (response is Map<String, dynamic>) {
        for (final section in _mapList(response['sections'])) {
          if (!branches.any((b) => b.id == section['id'])) {
            branches.add(BranchModel(
              id: section['id'] as int, name: 'قسم ${section['name']}', type: 'section',
            ));
          }
        }
      }
    } catch (_) {
      // Existing branches remain available if section loading fails.
    }
    if (!mounted) return;
    int? selectedBranchId = isEdit
        ? (existing['branch_id'] as int?)
        : (seedBranchId ?? _selectedBranchFilter ?? (branches.isNotEmpty ? branches.first.id : null));
    String selectedShift = (existing?['shift'] ?? 'day').toString();
    final notesController = TextEditingController(text: (existing?['notes'] ?? '').toString());

    final items = <Map<String, dynamic>>[];
    if (componentSeed != null) items.add(componentSeed);
    if (isEdit) {
      for (final raw in _mapList(existing['items'])) {
        final prod = raw['product'] as Map<String, dynamic>?;
        items.add({
          'product_id': raw['product_id'],
          'name': prod?['name'] ?? '',
          'unit': prod?['unit'] ?? '',
          'quantity': (double.tryParse('${raw['quantity'] ?? 1}') ?? 1),
        });
      }
    }

    int? currentProductId = _products.isNotEmpty ? _products.first['id'] as int? : null;
    final qtyController = TextEditingController(text: '1');
    bool submitting = false;
    bool importingCollection = false;
    bool previewLoading = false;
    String? formError = _productsError;
    String? collectionMessage;
    String? previewError;
    List<Map<String, dynamic>> previewComponents = [];
    List<Map<String, dynamic>> previewWarehouses = [];
    bool canCreateMaterialDraft = false;
    bool previewShortage = false;
    String previewCost = '0.00';
    int previewGeneration = 0;
    bool initializedPreview = false;

    List<Map<String, dynamic>> productionPayload() => [
      for (final item in items)
        {
          'product_id': item['product_id'],
          'quantity': AppNumericKeypadSheet.formatNumber((item['quantity'] as num).toDouble()),
        },
    ];

    Future<void> refreshPreview(BuildContext ctx, StateSetter setSheetState) async {
      if (!ctx.mounted) return;
      final generation = ++previewGeneration;
      final branchId = selectedBranchId;
      final productionItems = productionPayload();
      setSheetState(() {
        previewLoading = productionItems.isNotEmpty && branchId != null;
        previewError = null;
        previewComponents = [];
        previewWarehouses = [];
        canCreateMaterialDraft = false;
        previewShortage = false;
        previewCost = '0.00';
      });
      if (!previewLoading) return;

      try {
        final res = await _api.post('/api/v1/manufacturing/preview/', body: {
          'branch_id': branchId,
          'items': productionItems,
        });
        if (!ctx.mounted || generation != previewGeneration) return;
        if (res is! Map<String, dynamic> || res['ok'] != true) {
          throw ApiException('تعذر تحميل معاينة الخامات.');
        }
        setSheetState(() {
          previewLoading = false;
          previewComponents = _mapList(res['components']);
          previewWarehouses = _mapList(res['warehouses']).where((warehouse) => warehouse['id'] is int).toList();
          canCreateMaterialDraft = res['can_create_material_draft'] == true;
          previewShortage = res['has_shortage'] == true;
          previewCost = '${res['total_batch_cost'] ?? '0.00'}';
        });
      } catch (e) {
        if (!ctx.mounted || generation != previewGeneration) return;
        setSheetState(() {
          previewLoading = false;
          previewError = e.toString();
        });
      }
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            if (!initializedPreview) {
              initializedPreview = true;
              if (items.isNotEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  unawaited(refreshPreview(ctx, setSheetState));
                });
              }
            }
            final currentProd = _products.where((p) => p['id'] == currentProductId).firstOrNull;
            final currentProdLabel = currentProd != null
                ? '${currentProd['name']} (${currentProd['unit'] ?? ''})'
                : 'اختر الصنف المصنّع...';
            final warehouseShortages = previewComponents.where((component) {
              final shortage = component['request_quantity'] ?? component['planned_quantity'];
              return component['supply_type'] == 'warehouse' &&
                  component['component_id'] is int &&
                  shortage is num && shortage.isFinite && shortage > 0;
            }).toList();

            Future<void> createMaterialDraft() async {
              final branchId = selectedBranchId;
              if (branchId == null || previewLoading || !canCreateMaterialDraft) return;
              final draftId = await _showMaterialRequestDialog(
                ctx,
                branchId: branchId,
                items: productionPayload(),
                shortages: warehouseShortages,
                warehouses: previewWarehouses,
              );
              if (mounted && ctx.mounted && draftId != null) {
                AppFeedback.showSuccess(context, 'تم إنشاء مسودة طلب الخامات #$draftId');
              }
            }

            Future<void> importCollection({bool fromSection = false}) async {
              final branchId = selectedBranchId;
              if (branchId == null || importingCollection || submitting) return;
              setSheetState(() {
                importingCollection = true;
                collectionMessage = null;
              });
              try {
                final response = await _api.get(
                  fromSection ? '/api/v1/manufacturing/section-suggestions/' : '/api/v1/manufacturing/collection-suggestions/',
                  queryParams: {'branch_id': branchId},
                );
                if (!ctx.mounted || branchId != selectedBranchId) return;
                if (response is! Map<String, dynamic> || response['ok'] != true) {
                  throw ApiException('تعذر تحميل احتياجات التجميعة العامة.');
                }
                final suggestions = <Map<String, dynamic>>[];
                for (final item in _mapList(response['items'])) {
                  final quantity = double.tryParse('${item['quantity']}');
                  if (item['product_id'] is int && quantity != null && quantity.isFinite && quantity > 0) {
                    suggestions.add({...item, 'quantity': quantity});
                  }
                }
                if (suggestions.isEmpty) {
                  setSheetState(() => collectionMessage = 'لا توجد احتياجات تصنيع في التجميعة العامة لهذا الفرع.');
                  return;
                }
                final confirmed = await showDialog<bool>(
                  context: ctx,
                  builder: (dialogContext) => AlertDialog(
                    scrollable: true,
                    title: Text(fromSection ? 'احتياجات إنتاج القسم' : 'استيراد من التجميعة العامة'),
                    content: SizedBox(
                      width: 440,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (items.isNotEmpty)
                            const Text('ستُضاف هذه الكميات إلى الكميات الموجودة في أمر التشغيل.'),
                          for (final item in suggestions)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${item['name']}'),
                              subtitle: Text('${AppNumericKeypadSheet.formatNumber(item['quantity'] as double)} ${item['unit'] ?? ''}'),
                            ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
                      FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('إضافة الكميات')),
                    ],
                  ),
                );
                if (!ctx.mounted || confirmed != true || branchId != selectedBranchId) return;
                setSheetState(() {
                  for (final suggestion in suggestions) {
                    final match = items.where((item) => item['product_id'] == suggestion['product_id']).firstOrNull;
                    if (match == null) {
                      items.add(suggestion);
                    } else {
                      match['quantity'] = (match['quantity'] as num) + (suggestion['quantity'] as num);
                    }
                  }
                });
                unawaited(refreshPreview(ctx, setSheetState));
              } catch (e) {
                if (ctx.mounted && branchId == selectedBranchId) {
                  setSheetState(() => collectionMessage = e.toString());
                }
              } finally {
                if (ctx.mounted) setSheetState(() => importingCollection = false);
              }
            }

            Future<void> submitOrder(String statusMode) async {
              setSheetState(() {
                submitting = true;
                formError = null;
              });
              final payload = {
                'branch_id': selectedBranchId,
                'shift': selectedShift,
                'notes': notesController.text.trim(),
                'status': statusMode,
                'items': productionPayload(),
              };
              try {
                if (isEdit) {
                  await _api.post('/api/v1/manufacturing/${existing['id']}/update/', idempotencyKey: _uuid.v4(), body: payload);
                  if (isDraftEdit && statusMode == 'confirmed') {
                    await _api.post('/api/v1/manufacturing/${existing['id']}/confirm/', idempotencyKey: _uuid.v4(), body: const {});
                  }
                } else {
                  await _api.post('/api/v1/manufacturing/create/', idempotencyKey: _uuid.v4(), body: payload);
                }
                if (!mounted) return;
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                AppFeedback.showSuccess(
                  context,
                  statusMode == 'draft'
                      ? 'تم حفظ أمر التشغيل كمسودة بنجاح'
                      : (isEdit ? 'تم تحديث أمر التصنيع وتسوية المخزون بنجاح' : 'تم اعتماد أمر التشغيل وخصم الخامات بنجاح'),
                );
                await _loadData();
              } catch (e) {
                if (ctx.mounted) {
                  setSheetState(() {
                    submitting = false;
                    formError = e.toString();
                  });
                }
              }
            }

            return Padding(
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
                            isEdit ? 'تعديل أمر تصنيع #${existing['id']}' : 'أمر تصنيع وتشغيل جديد',
                            style: const TextStyle(fontFamily: 'Cairo', fontSize: 17.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AppInlineError(message: formError),
                    if (branches.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'فرع / مصنع التشغيل *', isDense: true),
                        initialValue: branches.any((b) => b.id == selectedBranchId) ? selectedBranchId : branches.first.id,
                        items: branches.map((b) => DropdownMenuItem<int>(value: b.id, child: Text(b.name, style: const TextStyle(fontFamily: 'Cairo')))).toList(),
                        onChanged: isEdit || importingCollection
                            ? null
                            : (val) {
                                setSheetState(() {
                                  selectedBranchId = val;
                                  collectionMessage = null;
                                });
                                unawaited(refreshPreview(ctx, setSheetState));
                              },
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'الوردية', isDense: true),
                            initialValue: selectedShift,
                            items: const [
                              DropdownMenuItem(value: 'day', child: Text('صباحية', style: TextStyle(fontFamily: 'Cairo'))),
                              DropdownMenuItem(value: 'night', child: Text('مسائية', style: TextStyle(fontFamily: 'Cairo'))),
                            ],
                            onChanged: (val) => setSheetState(() => selectedShift = val ?? 'day'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: notesController,
                            decoration: const InputDecoration(labelText: 'ملاحظات التشغيل', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text('الأصناف المنتجة (${items.length}):', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14)),
                    if (!isEdit) ...[
                      OutlinedButton.icon(
                        onPressed: importingCollection || submitting || selectedBranchId == null ? null : () => importCollection(fromSection: true),
                        icon: const Icon(Icons.ac_unit, size: 20),
                        label: const Text('احتياجات إنتاج القسم'),
                      ),
                      OutlinedButton.icon(
                        onPressed: importingCollection || submitting || selectedBranchId == null ? null : () => importCollection(),
                        icon: importingCollection
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.playlist_add_rounded, size: 20),
                        label: const Text('استيراد من التجميعة العامة'),
                      ),
                      AppInlineError(message: collectionMessage),
                    ],
                    const SizedBox(height: 6),
                    ...items.asMap().entries.map((entry) {
                      final item = entry.value;
                      final qtyVal = (item['quantity'] as num).toDouble();
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.check_circle_outline, color: AppColors.success),
                        title: Text('${item['name']}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                        subtitle: Text('الكمية: ${AppNumericKeypadSheet.formatNumber(qtyVal)} ${item['unit'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo')),
                        onTap: () async {
                          final edited = await FastQuantityDialSheet.show(
                            ctx,
                            title: '${item['name']}',
                            unit: '${item['unit'] ?? 'وحدة'}',
                            initialValue: qtyVal,
                          );
                          if (ctx.mounted && edited != null && edited > 0) {
                            setSheetState(() => items[entry.key]['quantity'] = edited);
                            unawaited(refreshPreview(ctx, setSheetState));
                          }
                        },
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.dialpad_rounded, size: 19, color: AppColors.primary),
                              onPressed: () async {
                                final edited = await FastQuantityDialSheet.show(
                                  ctx,
                                  title: '${item['name']}',
                                  unit: '${item['unit'] ?? 'وحدة'}',
                                  initialValue: qtyVal,
                                );
                                if (ctx.mounted && edited != null && edited > 0) {
                                  setSheetState(() => items[entry.key]['quantity'] = edited);
                                  unawaited(refreshPreview(ctx, setSheetState));
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: AppColors.error),
                              onPressed: () {
                                setSheetState(() => items.removeAt(entry.key));
                                unawaited(refreshPreview(ctx, setSheetState));
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InkWell(
                            onTap: () async {
                              final picked = await _pickProductDialog(ctx, currentProductId);
                              if (picked != null && ctx.mounted) {
                                setSheetState(() => currentProductId = picked['id'] as int?);
                              }
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'منتج التصنيع (BOM) — اضغط للبحث',
                                isDense: true,
                                suffixIcon: Icon(Icons.search_rounded),
                              ),
                              child: Text(
                                currentProdLabel,
                                style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5, fontWeight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: AppNumericField(
                                  controller: qtyController,
                                  label: 'الكمية المنتجة',
                                  isDense: true,
                                  quickAddValues: const [1, 5, 10, 25],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('إضافة'),
                                onPressed: () {
                                  final q = double.tryParse(qtyController.text.trim()) ?? 0;
                                  if (currentProductId == null) {
                                    setSheetState(() => formError = 'اختر منتج التصنيع أولاً.');
                                    return;
                                  }
                                  if (q <= 0) {
                                    setSheetState(() => formError = 'أدخل كمية منتجة أكبر من صفر.');
                                    return;
                                  }
                                  final p = _products.firstWhere((x) => x['id'] == currentProductId);
                                  setSheetState(() {
                                    formError = null;
                                    final existingIdx = items.indexWhere((it) => it['product_id'] == currentProductId);
                                    if (existingIdx >= 0) {
                                      items[existingIdx]['quantity'] = (items[existingIdx]['quantity'] as double) + q;
                                    } else {
                                      items.add({
                                        'product_id': currentProductId,
                                        'name': p['name'],
                                        'unit': p['unit'] ?? '',
                                        'quantity': q,
                                      });
                                    }
                                  });
                                  unawaited(refreshPreview(ctx, setSheetState));
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (items.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: previewShortage ? AppColors.dangerSoft : AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: previewShortage ? AppColors.error.withValues(alpha: 0.4) : AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  previewShortage ? Icons.warning_amber_rounded : Icons.inventory_2_outlined,
                                  color: previewShortage ? AppColors.error : AppColors.primary,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    previewShortage ? 'عجز ببعض الخامات المطلوبة' : 'معاينة الخامات المطلوبة',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: previewShortage ? AppColors.error : AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (!previewLoading && previewError == null)
                                  Text(
                                    'التكلفة: $previewCost ج.م',
                                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                  ),
                              ],
                            ),
                            if (previewLoading)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: LinearProgressIndicator(minHeight: 3),
                              )
                            else if (previewError != null) ...[
                              AppInlineError(message: previewError),
                              TextButton.icon(
                                onPressed: () => refreshPreview(ctx, setSheetState),
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('إعادة تحميل المعاينة'),
                              ),
                            ] else ...[
                              ...previewComponents.map((c) {
                                final isShort = c['is_short'] == true;
                                final supplyLabel = switch (c['supply_type']) {
                                  'warehouse' => 'من المخزن',
                                  'manufacture' => 'يُصنّع',
                                  'unknown' => 'مصدر غير محدد',
                                  _ => '',
                                };
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                    Row(children: [
                                      Expanded(
                                        child: Text(
                                          '${c['name']} (${c['unit']})${supplyLabel.isEmpty ? '' : ' • $supplyLabel'}',
                                          style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                                        ),
                                      ),
                                      Text(
                                        isShort
                                            ? 'مطلوب ${c['planned_quantity']} / متاح ${c['available_quantity']}'
                                            : '${c['planned_quantity']} (متاح ${c['available_quantity']})',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: isShort ? AppColors.error : AppColors.success,
                                        ),
                                      ),
                                    ]),
                                    if (isShort && c['can_manufacture'] == true)
                                      TextButton.icon(
                                        icon: const Icon(Icons.precision_manufacturing_outlined, size: 18),
                                        label: const Text('إنشاء أمر إنتاج للمكون'),
                                        onPressed: () async {
                                          await _showManufacturingFormSheet(
                                            seedBranchId: selectedBranchId,
                                            componentSeed: {
                                              'product_id': c['component_id'],
                                              'name': c['name'],
                                              'unit': c['unit'],
                                              'quantity': (c['shortage_quantity'] as num).toDouble(),
                                            },
                                          );
                                          if (ctx.mounted) await refreshPreview(ctx, setSheetState);
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              if (canCreateMaterialDraft && warehouseShortages.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                if (previewWarehouses.isEmpty)
                                  const Text('لا توجد مخازن متاحة لطلب الخامات لهذا الفرع.')
                                else
                                  OutlinedButton.icon(
                                    onPressed: submitting || importingCollection ? null : createMaterialDraft,
                                    icon: const Icon(Icons.playlist_add_rounded, size: 20),
                                    label: const Text('إنشاء مسودة طلب خامات'),
                                  ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        if (!isEdit || isDraftEdit) ...[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: submitting || importingCollection || items.isEmpty || selectedBranchId == null ? null : () => submitOrder('draft'),
                              child: const Text('حفظ كمسودة'),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            onPressed: submitting || importingCollection || items.isEmpty || selectedBranchId == null ? null : () => submitOrder('confirmed'),
                            child: submitting
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : Text(isEdit && !isDraftEdit ? 'حفظ التعديلات وتسوية الخام' : 'اعتماد وترحيل للمخزون'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    qtyController.dispose();
    notesController.dispose();
  }

  void _showDetailSheet(Map<String, dynamic> order) {
    final items = _mapList(order['items']);
    final consumptions = _mapList(order['consumptions']);
    final branchName = (order['branch'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
    final status = (order['status'] ?? 'confirmed').toString();
    final statusDisplay = (order['status_display'] ?? 'معتمد').toString();
    final shiftDisplay = (order['shift_display'] ?? '').toString();
    final totalCost = order['total_cost'] ?? '0.00';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheetCtx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(sheetCtx).size.height * 0.88),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('أمر تصنيع #${order['id']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 18, fontWeight: FontWeight.bold))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: status == 'confirmed'
                        ? AppColors.primaryLight
                        : (status == 'draft' ? AppColors.warning.withValues(alpha: 0.15) : AppColors.dangerSoft),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    statusDisplay,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: status == 'confirmed'
                          ? AppColors.primaryDark
                          : (status == 'draft' ? AppColors.warning : AppColors.error),
                    ),
                  ),
                ),
                IconButton(onPressed: () => Navigator.pop(sheetCtx), icon: const Icon(Icons.close)),
              ],
            ),
            Text(
              'الفرع: $branchName • ${order['date'] ?? ''}${shiftDisplay.isNotEmpty ? ' • $shiftDisplay' : ''} • التكلفة: $totalCost ج.م',
              style: const TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: AppColors.textSecondary),
            ),
            if ((order['notes'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('ملاحظات: ${order['notes']}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
              ),
            const Divider(height: 20),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text('المنتجات المصنعة:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14.5)),
                  const SizedBox(height: 6),
                  ...items.map((item) {
                    final prod = item['product'] as Map<String, dynamic>?;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${prod?['name'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
                      trailing: Text('${item['quantity']} ${prod?['unit'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: AppColors.primary)),
                    );
                  }),
                  if (consumptions.isNotEmpty) ...[
                    const Divider(height: 18),
                    const Text('الخامات المستهلكة من المخزون:', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(height: 6),
                    ...consumptions.map((c) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${c['component_name'] ?? ''}', style: const TextStyle(fontFamily: 'Cairo', fontSize: 13.5)),
                          trailing: Text(
                            '-${c['actual_quantity']} ${c['unit'] ?? ''}',
                            style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, color: AppColors.error),
                          ),
                        )),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (status == 'draft') ...[
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.success),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text('اعتماد وترحيل للمخزون'),
                onPressed: () {
                  Navigator.pop(sheetCtx);
                  _confirmDraftOrder(order['id'] as int);
                },
              ),
              const SizedBox(height: 8),
            ],
            if (status != 'canceled')
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: AppColors.error, side: const BorderSide(color: AppColors.error)),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('حذف وعكس المخزون'),
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        _deleteOrder(order['id'] as int);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('تعديل الكميات'),
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        _showManufacturingFormSheet(existing: order);
                      },
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final canCreate = auth.allows('manufacturing');
    final branches = auth.allBranches.isNotEmpty ? auth.allBranches : auth.userBranches;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('التصنيع وأوامر التشغيل'),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), tooltip: 'تحديث', onPressed: _loadData)],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.precision_manufacturing_rounded),
              label: const Text('أمر تشغيل جديد', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
              onPressed: () => _showManufacturingFormSheet(),
            )
          : null,
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    ('all', 'الكل'),
                    ('confirmed', 'معتمد'),
                    ('draft', 'مسودة'),
                    ('canceled', 'ملغي'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                        label: Text(
                          entry.$2,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: _selectedStatusFilter == entry.$1 ? Colors.white : AppColors.textPrimary,
                          ),
                        ),
                        selected: _selectedStatusFilter == entry.$1,
                        selectedColor: AppColors.primaryDark,
                        onSelected: (_) {
                          setState(() => _selectedStatusFilter = entry.$1);
                          _loadData();
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (branches.isNotEmpty)
            Container(
              color: Colors.white,
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                children: [
                  ChoiceChip(
                    label: Text('كل الفروع', style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _selectedBranchFilter == null ? Colors.white : AppColors.textPrimary)),
                    selected: _selectedBranchFilter == null,
                    selectedColor: AppColors.primary,
                    onSelected: (_) {
                      setState(() => _selectedBranchFilter = null);
                      _loadData();
                    },
                  ),
                  ...branches.map((b) {
                    final sel = _selectedBranchFilter == b.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(b.name, style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: sel ? Colors.white : AppColors.textPrimary)),
                        selected: sel,
                        selectedColor: AppColors.primary,
                        onSelected: (_) {
                          setState(() => _selectedBranchFilter = b.id);
                          _loadData();
                        },
                      ),
                    );
                  }),
                ],
              ),
            ),
          Expanded(
            child: _isLoading
                ? const AppLoadingView(message: 'جاري تحميل أوامر التصنيع...')
                : _error != null
                    ? AppErrorView(message: _error!, onRetry: _loadData)
                    : _orders.isEmpty
                        ? AppEmptyView(
                            title: 'لا توجد أوامر تشغيل مسجلة',
                            icon: Icons.precision_manufacturing_outlined,
                            actionLabel: 'إنشاء أمر تشغيل',
                            onAction: canCreate ? () => _showManufacturingFormSheet() : null,
                          )
                        : RefreshIndicator(
                            onRefresh: _loadData,
                            color: AppColors.primary,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                              itemCount: _orders.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (ctx, i) {
                                final order = _orders[i];
                                final itemsCount = (order['items'] as List<dynamic>?)?.length ?? 0;
                                final branchName = (order['branch'] as Map<String, dynamic>?)?['name']?.toString() ?? '';
                                final status = (order['status'] ?? 'confirmed').toString();
                                final statusDisplay = (order['status_display'] ?? 'معتمد').toString();
                                final totalCost = order['total_cost'] ?? '0.00';
                                return InkWell(
                                  onTap: () => _showDetailSheet(order),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: status == 'confirmed'
                                                ? AppColors.primaryLight
                                                : (status == 'draft' ? AppColors.warning.withValues(alpha: 0.14) : AppColors.dangerSoft),
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            Icons.factory_outlined,
                                            color: status == 'confirmed'
                                                ? AppColors.primary
                                                : (status == 'draft' ? AppColors.warning : AppColors.error),
                                            size: 24,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      'أمر تشغيل #${order['id']} • $branchName',
                                                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 14.5, fontWeight: FontWeight.bold),
                                                    ),
                                                  ),
                                                  Text(
                                                    statusDisplay,
                                                    style: TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.bold,
                                                      color: status == 'confirmed'
                                                          ? AppColors.success
                                                          : (status == 'draft' ? AppColors.warning : AppColors.error),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                'التاريخ: ${order['date'] ?? ''} • $itemsCount أصناف • التكلفة: $totalCost ج.م',
                                                style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: AppColors.textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(Icons.chevron_left_rounded, size: 20, color: AppColors.textMuted),
                                      ],
                                    ),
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
