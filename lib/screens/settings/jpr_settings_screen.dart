import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';

class JprSettingsScreen extends StatefulWidget {
  const JprSettingsScreen({super.key});

  @override
  State<JprSettingsScreen> createState() => _JprSettingsScreenState();
}

class _JprSettingsScreenState extends State<JprSettingsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  List<Map<String, dynamic>> _branches = [];
  Set<int> _enabledIds = {};
  int _jprProductsCount = 0;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadSettings();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/api/v1/catalog/jpr-settings/');
      if (!mounted) return;
      final map = res is Map<String, dynamic> ? res : <String, dynamic>{};
      final rawBranches = (map['branches'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
      setState(() {
        _branches = rawBranches;
        _enabledIds = {
          for (final b in rawBranches)
            if (b['show_jpr_components'] == true && b['id'] is int) b['id'] as int,
        };
        _jprProductsCount = (map['jpr_products_count'] as num?)?.toInt() ?? 0;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _isSaving = true);
    try {
      await _api.post(
        '/api/v1/catalog/jpr-settings/',
        body: {'enabled_branch_ids': _enabledIds.toList()..sort()},
      );
      if (!mounted) return;
      await context.read<AuthProvider>().refreshSession();
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppFeedback.showSuccess(context, 'تم حفظ إعدادات فروع JPR بنجاح.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      AppFeedback.showError(context, e.toString());
    }
  }

  List<Map<String, dynamic>> get _filteredBranches {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (q.isEmpty) return _branches;
    return _branches
        .where((b) => (b['name']?.toString() ?? '').toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredBranches;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'إعدادات فروع JPR',
          style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _isSaving ? null : _loadSettings,
            tooltip: 'تحديث',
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
          ? const AppLoadingView(message: 'جاري تحميل إعدادات الفروع...')
          : _error != null
              ? AppErrorView(message: _error!, onRetry: _loadSettings)
              : Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _summaryStat(
                                    'الفروع المفعّلة',
                                    '${_enabledIds.length} من ${_branches.length}',
                                    AppColors.primary,
                                  ),
                                ),
                                Container(width: 1, height: 38, color: AppColors.border),
                                Expanded(
                                  child: _summaryStat(
                                    'أصناف JPR النشطة',
                                    '$_jprProductsCount صنف',
                                    AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.primaryLight),
                            ),
                            child: const Text(
                              'حدّد الفروع التي تظهر لها صفحة «مكونات الأصناف» للشيف على الويب والتابلت بصرف النظر عن اسم الفرع.',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primaryDark,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              hintText: 'ابحث باسم الفرع...',
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (final branch in filtered) ...[
                            Builder(
                              builder: (context) {
                                final id = branch['id'] as int? ?? 0;
                                final enabled = _enabledIds.contains(id);
                                final typeDisplay = branch['type_display']?.toString() ??
                                    branch['type']?.toString() ??
                                    '';
                                final parentName = branch['parent_name']?.toString();
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Material(
                                    color: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      side: BorderSide(
                                        color: enabled ? AppColors.primary : AppColors.border,
                                        width: enabled ? 1.4 : 1,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: SwitchListTile(
                                      value: enabled,
                                      activeThumbColor: AppColors.primary,
                                      title: Text(
                                        branch['name']?.toString() ?? '',
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      subtitle: Text(
                                        parentName != null && parentName.isNotEmpty
                                            ? '$typeDisplay ($parentName)'
                                            : typeDisplay,
                                        style: const TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                      onChanged: (val) {
                                        setState(() {
                                          if (val) {
                                            _enabledIds.add(id);
                                          } else {
                                            _enabledIds.remove(id);
                                          }
                                        });
                                      },
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: SafeArea(
                        top: false,
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _isSaving ? null : _saveSettings,
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.check_rounded),
                            label: Text(_isSaving ? 'جاري الحفظ...' : 'حفظ الإعدادات'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _summaryStat(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}
