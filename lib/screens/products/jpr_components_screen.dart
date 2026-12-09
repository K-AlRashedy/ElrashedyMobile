import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:provider/provider.dart';

import '../../core/constants/colors.dart';
import '../../core/layout.dart';
import '../../core/network/api_client.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/async_views.dart';
import '../../widgets/product_avatar.dart';
import '../settings/jpr_settings_screen.dart';

class JprComponentsScreen extends StatefulWidget {
  const JprComponentsScreen({super.key});

  @override
  State<JprComponentsScreen> createState() => _JprComponentsScreenState();
}

class _JprComponentsScreenState extends State<JprComponentsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final NumberFormat _qtyFormatter = NumberFormat('#,##0.###', 'en_US');

  bool _isLoading = true;
  String? _error;
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _sections = [];

  int? _selectedSectionId;
  int? _selectedProductId;
  double _multiplier = 1.0;
  final Map<int, Set<int>> _checkedByProduct = {};
  final Set<String> _expandedSubRecipes = {};

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCatalog();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/api/v1/catalog/jpr-components/');
      if (!mounted) return;
      final map = res is Map<String, dynamic> ? res : <String, dynamic>{};
      final rawProducts = (map['products'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final rawSections = (map['sections'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();

      setState(() {
        _products = rawProducts;
        _sections = rawSections;
        _isLoading = false;
        if (_products.isNotEmpty) {
          final stillExists = _products.any((p) => p['id'] == _selectedProductId);
          if (!stillExists) {
            _selectedProductId = _products.first['id'] as int?;
            _multiplier = 1.0;
          }
        } else {
          _selectedProductId = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  List<Map<String, dynamic>> get _filteredProducts {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _products.where((p) {
      if (_selectedSectionId != null) {
        final secs = (p['menu_sections'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>();
        if (!secs.any((s) => s['id'] == _selectedSectionId)) {
          return false;
        }
      }
      if (q.isEmpty) return true;
      final name = (p['name']?.toString() ?? '').toLowerCase();
      if (name.contains(q)) return true;
      final comps = (p['components'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>();
      return comps.any((c) => (c['name']?.toString() ?? '').toLowerCase().contains(q));
    }).toList();
  }

  String _formatQty(num? value) {
    final v = (value ?? 0).toDouble();
    final rounded = (v * 1000).round() / 1000;
    return _qtyFormatter.format(rounded);
  }

  String? _secondaryConversion(double qty, Map<String, dynamic> comp) {
    final secName = comp['secondary_unit_name']?.toString();
    final div = (comp['secondary_divisor'] as num?)?.toDouble() ?? 0;
    if (secName == null || secName.isEmpty || div <= 1) return null;
    if (qty < div * 0.25) return null;
    return '= ${_formatQty(qty / div)} $secName';
  }

  ProductModel _toAvatarModel(Map<String, dynamic> item) {
    return ProductModel(
      id: item['id'] as int? ?? 0,
      name: item['name']?.toString() ?? '',
      unit: item['output_unit']?.toString() ?? '',
      category: item['store_name']?.toString() ?? 'عام',
      price: 0,
      isSold: false,
      image: item['image']?.toString(),
    );
  }

  void _selectProduct(int productId, {required bool tablet}) {
    setState(() {
      if (_selectedProductId != productId) {
        _selectedProductId = productId;
        _multiplier = 1.0;
      }
    });
    if (!tablet) {
      final product = _products.firstWhere(
        (p) => p['id'] == productId,
        orElse: () => <String, dynamic>{},
      );
      if (product.isEmpty) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _JprRecipeFullScreen(
            product: product,
            formatQty: _formatQty,
            secondaryConversion: _secondaryConversion,
            toAvatarModel: _toAvatarModel,
          ),
        ),
      );
    }
  }

  void _toggleComponentCheck(int productId, int compId) {
    setState(() {
      final set = _checkedByProduct.putIfAbsent(productId, () => <int>{});
      if (!set.add(compId)) {
        set.remove(compId);
      }
    });
  }

  void _resetChecks(int productId) {
    setState(() {
      _checkedByProduct.remove(productId);
    });
  }

  void _toggleSubRecipe(int productId, int compId) {
    final key = '$productId:$compId';
    setState(() {
      if (!_expandedSubRecipes.add(key)) {
        _expandedSubRecipes.remove(key);
      }
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const JprSettingsScreen()),
    );
    if (mounted) {
      await context.read<AuthProvider>().refreshSession();
      _loadCatalog();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final filtered = _filteredProducts;
    final selectedProduct = filtered.cast<Map<String, dynamic>?>().firstWhere(
          (p) => p?['id'] == _selectedProductId,
          orElse: () => filtered.isNotEmpty ? filtered.first : null,
        );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 8,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primaryLight),
              ),
              child: const Icon(
                Icons.restaurant_menu_rounded,
                color: AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Text(
                'مكونات الأصناف',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (!_isLoading && _error == null) ...[
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.primaryLight),
                ),
                child: Text(
                  '${_products.length} صنف',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (auth.canManageJprSettings)
            IconButton(
              onPressed: _openSettings,
              tooltip: 'إعدادات فروع JPR',
              icon: const Icon(Icons.tune_rounded),
            ),
          IconButton(
            onPressed: _loadCatalog,
            tooltip: 'تحديث المكونات',
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 6),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: _isLoading
          ? const AppLoadingView(message: 'جاري تحميل مكونات الأصناف...')
          : _error != null
              ? AppErrorView(message: _error!, onRetry: _loadCatalog)
              : _products.isEmpty
                  ? _buildEmptyCatalogState(auth)
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final tablet = usesTabletLayout(context, constraints.maxWidth);
                        if (!tablet) {
                          return _buildMasterPanel(filtered, null, tablet: false);
                        }
                        final masterWidth = constraints.maxWidth >= 1040 ? 348.0 : 300.0;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: masterWidth,
                              child: _buildMasterPanel(
                                filtered,
                                selectedProduct?['id'] as int?,
                                tablet: true,
                              ),
                            ),
                            const VerticalDivider(width: 1, color: AppColors.border),
                            Expanded(
                              child: selectedProduct == null
                                  ? _buildNoFilterMatchDetail()
                                  : _JprRecipePanel(
                                      key: ValueKey<int>(selectedProduct['id'] as int),
                                      product: selectedProduct,
                                      multiplier: _multiplier,
                                      checkedIds: _checkedByProduct[selectedProduct['id'] as int] ?? const {},
                                      expandedSubRecipes: _expandedSubRecipes,
                                      formatQty: _formatQty,
                                      secondaryConversion: _secondaryConversion,
                                      toAvatarModel: _toAvatarModel,
                                      onMultiplierChanged: (val) => setState(() => _multiplier = val),
                                      onToggleComponent: (compId) => _toggleComponentCheck(
                                        selectedProduct['id'] as int,
                                        compId,
                                      ),
                                      onResetChecks: () => _resetChecks(selectedProduct['id'] as int),
                                      onToggleSubRecipe: (compId) => _toggleSubRecipe(
                                        selectedProduct['id'] as int,
                                        compId,
                                      ),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
    );
  }

  Widget _buildEmptyCatalogState(AuthProvider auth) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.restaurant_menu_rounded,
                  size: 34,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'لا توجد أصناف JPR مفعّلة حتى الآن',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'عند تفعيل خيار «صنف جي بي ار» وإضافة المقادير لأي صنف، سيظهر هنا تلقائياً بصورة واضحة للشيف.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13.5,
                  height: 1.6,
                  color: AppColors.textSecondary,
                ),
              ),
              if (auth.canManageJprSettings) ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: _openSettings,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('إعدادات فروع JPR'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoFilterMatchDetail() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off_rounded, size: 48, color: AppColors.textMuted),
          SizedBox(height: 12),
          Text(
            'لا توجد أصناف مطابقة لبحثك',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMasterPanel(
    List<Map<String, dynamic>> filtered,
    int? activeId, {
    required bool tablet,
  }) {
    return ColoredBox(
      color: Colors.white,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'ابحث باسم الصنف أو المكوّن...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 21),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                    filled: true,
                    fillColor: AppColors.surfaceSubtle,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                if (_sections.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _sectionChip('الكل', null),
                        const SizedBox(width: 6),
                        for (final sec in _sections) ...[
                          _sectionChip(
                            sec['name']?.toString() ?? '',
                            sec['id'] as int?,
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
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'لا توجد أصناف مطابقة للبحث',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _loadCatalog,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final id = item['id'] as int? ?? 0;
                        final selected = tablet && id == activeId;
                        final compsCount = item['components_count'] as int? ?? 0;
                        final secs = (item['menu_sections'] as List<dynamic>? ?? [])
                            .whereType<Map<String, dynamic>>()
                            .map((s) => s['name']?.toString() ?? '')
                            .where((s) => s.isNotEmpty)
                            .join(' · ');
                        final subtitle = secs.isNotEmpty
                            ? secs
                            : (item['store_name']?.toString() ?? 'عام');

                        return Material(
                          color: selected ? AppColors.primarySoft : AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _selectProduct(id, tablet: tablet),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 74),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected ? AppColors.primary : AppColors.border,
                                  width: selected ? 1.6 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  ProductAvatar(
                                    product: _toAvatarModel(item),
                                    size: 50,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          item['name']?.toString() ?? '',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: selected
                                                ? AppColors.primaryDark
                                                : AppColors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            color: AppColors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: selected ? AppColors.primary : Colors.white,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: selected ? AppColors.primary : AppColors.border,
                                      ),
                                    ),
                                    child: Text(
                                      '$compsCount مكون',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: selected ? Colors.white : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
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

  Widget _sectionChip(String label, int? sectionId) {
    final selected = _selectedSectionId == sectionId;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : AppColors.textSecondary,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      backgroundColor: AppColors.surfaceSubtle,
      selectedColor: AppColors.primary,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (_) => setState(() => _selectedSectionId = sectionId),
    );
  }
}

class _JprRecipeFullScreen extends StatefulWidget {
  final Map<String, dynamic> product;
  final String Function(num?) formatQty;
  final String? Function(double, Map<String, dynamic>) secondaryConversion;
  final ProductModel Function(Map<String, dynamic>) toAvatarModel;

  const _JprRecipeFullScreen({
    required this.product,
    required this.formatQty,
    required this.secondaryConversion,
    required this.toAvatarModel,
  });

  @override
  State<_JprRecipeFullScreen> createState() => _JprRecipeFullScreenState();
}

class _JprRecipeFullScreenState extends State<_JprRecipeFullScreen> {
  double _multiplier = 1.0;
  final Set<int> _checkedIds = {};
  final Set<String> _expandedSubRecipes = {};

  @override
  Widget build(BuildContext context) {
    final productId = widget.product['id'] as int? ?? 0;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.product['name']?.toString() ?? 'المكونات',
          style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: _JprRecipePanel(
        product: widget.product,
        multiplier: _multiplier,
        checkedIds: _checkedIds,
        expandedSubRecipes: _expandedSubRecipes,
        formatQty: widget.formatQty,
        secondaryConversion: widget.secondaryConversion,
        toAvatarModel: widget.toAvatarModel,
        onMultiplierChanged: (v) => setState(() => _multiplier = v),
        onToggleComponent: (compId) => setState(() {
          if (!_checkedIds.add(compId)) _checkedIds.remove(compId);
        }),
        onResetChecks: () => setState(() => _checkedIds.clear()),
        onToggleSubRecipe: (compId) => setState(() {
          final key = '$productId:$compId';
          if (!_expandedSubRecipes.add(key)) _expandedSubRecipes.remove(key);
        }),
      ),
    );
  }
}

class _JprRecipePanel extends StatelessWidget {
  final Map<String, dynamic> product;
  final double multiplier;
  final Set<int> checkedIds;
  final Set<String> expandedSubRecipes;
  final String Function(num?) formatQty;
  final String? Function(double, Map<String, dynamic>) secondaryConversion;
  final ProductModel Function(Map<String, dynamic>) toAvatarModel;
  final ValueChanged<double> onMultiplierChanged;
  final ValueChanged<int> onToggleComponent;
  final VoidCallback onResetChecks;
  final ValueChanged<int> onToggleSubRecipe;

  const _JprRecipePanel({
    super.key,
    required this.product,
    required this.multiplier,
    required this.checkedIds,
    required this.expandedSubRecipes,
    required this.formatQty,
    required this.secondaryConversion,
    required this.toAvatarModel,
    required this.onMultiplierChanged,
    required this.onToggleComponent,
    required this.onResetChecks,
    required this.onToggleSubRecipe,
  });

  @override
  Widget build(BuildContext context) {
    final productId = product['id'] as int? ?? 0;
    final patch = (product['patch'] as num?)?.toDouble() ?? 1.0;
    final scaledYield = (patch > 0 ? patch : 1.0) * multiplier;
    final outputUnit = product['output_unit']?.toString() ?? 'وحدة';
    final sections = (product['menu_sections'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final components = (product['components'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Hero card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              ProductAvatar(product: toAvatarModel(product), size: 74),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.primaryLight),
                          ),
                          child: Text(
                            'المقادير لإنتاج ${formatQty(scaledYield)} $outputUnit',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ),
                        for (final sec in sections)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceMuted,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              sec['name']?.toString() ?? '',
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      product['name']?.toString() ?? '',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Batch multiplier bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.scale_rounded, size: 19, color: AppColors.primary),
                  SizedBox(width: 8),
                  Text(
                    'مضاعفة الكمية (الباتش):',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final preset in const [0.5, 1.0, 2.0, 3.0])
                    _MultiplierPill(
                      label: '×${formatQty(preset)}',
                      selected: (multiplier - preset).abs() < 0.001,
                      onTap: () => onMultiplierChanged(preset),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.remove_rounded, size: 18),
                          onPressed: () {
                            final next = ((multiplier - 0.5) * 100).round() / 100;
                            onMultiplierChanged(next < 0.25 ? 0.25 : next);
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '×${formatQty(multiplier)}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          onPressed: () {
                            final next = ((multiplier + 0.5) * 100).round() / 100;
                            onMultiplierChanged(next);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (checkedIds.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.successSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تم تجهيز ${checkedIds.length} من ${components.length} مكونات',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onResetChecks,
                  child: const Text(
                    'إعادة ضبط',
                    style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'المقادير المطلوبة (${components.length})',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const Text(
                'اضغط على المكوّن لتحديد تجهيزه',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (components.isEmpty)
          Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: const Column(
              children: [
                Icon(Icons.inventory_2_outlined, size: 38, color: AppColors.textMuted),
                SizedBox(height: 10),
                Text(
                  'لم تُضف مكونات لهذا الصنف بعد.',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < components.length; i++) ...[
            _buildIngredientCard(
              index: i,
              productId: productId,
              comp: components[i],
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _buildIngredientCard({
    required int index,
    required int productId,
    required Map<String, dynamic> comp,
  }) {
    final compId = comp['id'] as int? ?? index;
    final checked = checkedIds.contains(compId);
    final baseQty = (comp['quantity'] as num?)?.toDouble() ?? 0.0;
    final scaledQty = baseQty * multiplier;
    final unitName = comp['unit_name']?.toString() ?? '';
    final hint = secondaryConversion(scaledQty, comp);
    final subComponents = (comp['sub_components'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final hasSub = subComponents.isNotEmpty;
    final subOpen = expandedSubRecipes.contains('$productId:$compId');
    final subPatch = (comp['sub_patch'] as num?)?.toDouble() ?? 1.0;
    final subUnitName = comp['sub_unit_name']?.toString() ?? '';

    return Container(
      decoration: BoxDecoration(
        color: checked ? AppColors.primarySoft.withValues(alpha: 0.55) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: checked ? AppColors.success.withValues(alpha: 0.45) : AppColors.border,
          width: 1.1,
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => onToggleComponent(compId),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: checked ? AppColors.success : AppColors.surfaceSubtle,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: checked ? AppColors.success : AppColors.borderStrong,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: checked
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 20)
                        : Text(
                            '${index + 1}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textSecondary,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          comp['name']?.toString() ?? '',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: checked ? AppColors.textMuted : AppColors.textPrimary,
                            decoration: checked ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        if (hasSub) ...[
                          const SizedBox(height: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => onToggleSubRecipe(compId),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.primarySoft,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.primaryLight),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    subOpen
                                        ? Icons.keyboard_arrow_up_rounded
                                        : Icons.keyboard_arrow_down_rounded,
                                    size: 17,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'مكوّن مُجهّز · ${subComponents.length} مقادير داخلية',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        decoration: BoxDecoration(
                          color: checked ? AppColors.successSoft : AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: checked
                                ? AppColors.success.withValues(alpha: 0.35)
                                : AppColors.primaryLight,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              formatQty(scaledQty),
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryDark,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              unitName,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (hint != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          hint,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (hasSub && subOpen)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: const BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(18)),
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مكونات «${comp['name']}» للكمية المطلوبة (تشغيلة أساسية: ${formatQty(subPatch)} $subUnitName):',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final sub in subComponents) ...[
                    Builder(
                      builder: (context) {
                        final subRatio = subPatch > 0 ? (scaledQty / subPatch) : 1.0;
                        final subQty = ((sub['quantity'] as num?)?.toDouble() ?? 0.0) * subRatio;
                        final subHint = secondaryConversion(subQty, sub);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  sub['name']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                '${formatQty(subQty)} ${sub['unit_name'] ?? ''}'
                                '${subHint != null ? ' ($subHint)' : ''}',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MultiplierPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MultiplierPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
