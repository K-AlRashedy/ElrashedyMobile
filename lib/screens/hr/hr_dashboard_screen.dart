import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/colors.dart';
import '../../core/navigation/mobile_router.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/async_views.dart';

class HRDashboardScreen extends StatefulWidget {
  const HRDashboardScreen({super.key});

  @override
  State<HRDashboardScreen> createState() => _HRDashboardScreenState();
}

class _HRDashboardScreenState extends State<HRDashboardScreen> {
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic>? _data;
  bool _initialized = false;

  ApiClient get _api => context.read<ApiClient>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _loadDashboard();
    }
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final res = await _api.get('/api/v1/hr/dashboard/');
      if (!mounted) return;
      if (res is Map<String, dynamic>) {
        setState(() {
          _data = res;
          _isLoading = false;
        });
      } else {
        setState(() {
          _isLoading = false;
          _error = 'استجابة غير متوقعة من الخادم';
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

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final destinations = [
      for (final group in auth.navGroups)
        if (group.id == 'hr')
          for (final item in group.items)
            if (item.url != 'hr_dashboard') item,
    ];
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'لوحة شؤون العاملين',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
            onPressed: _loadDashboard,
          ),
        ],
      ),
      body: _isLoading
          ? const AppLoadingView(
              message: 'جاري تحميل مؤشرات الموارد البشرية...')
          : _error != null
              ? AppErrorView(message: _error!, onRetry: _loadDashboard)
              : RefreshIndicator(
                  onRefresh: _loadDashboard,
                  color: AppColors.primary,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final cards = [
                            if (auth.allows('employees_list'))
                              _buildMetricCard(
                                'الموظفون النشطون',
                                '${_data?['active_employees'] ?? 0} / ${_data?['total_employees'] ?? 0}',
                                Icons.people_outline_rounded,
                                AppColors.primary,
                              ),
                            if (auth.allows('branch_attendance'))
                              _buildMetricCard(
                                'حضور اليوم',
                                '${_data?['attendance']?['present'] ?? 0} حاضر',
                                Icons.how_to_reg_outlined,
                                AppColors.success,
                              ),
                            if (auth.allows('leave_requests'))
                              _buildMetricCard(
                                'إجازات معلقة',
                                '${_data?['pending_leaves'] ?? 0}',
                                Icons.event_busy_outlined,
                                AppColors.accent,
                              ),
                            if (auth.allows('penalties_list'))
                              _buildMetricCard(
                                'جزاءات قيد المراجعة',
                                '${_data?['pending_penalties'] ?? 0}',
                                Icons.gavel_outlined,
                                AppColors.error,
                              ),
                          ];
                          final columns = constraints.maxWidth >= 690 ? 4 : 2;
                          const gap = 12.0;
                          final width =
                              (constraints.maxWidth - (columns - 1) * gap) /
                                  columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final card in cards)
                                SizedBox(width: width, child: card),
                            ],
                          );
                        },
                      ),
                      if (destinations.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Text(
                          'شؤون العاملين',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 10),
                        for (final item in destinations) ...[
                          _buildNavigationCard(
                            title: item.title,
                            icon: item.iconData,
                            color: AppColors.primary,
                            onTap: () async {
                              await MobileRouter.openNavItem(context, item);
                              if (mounted) _loadDashboard();
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }

  Widget _buildMetricCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            title,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 11.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationCard({
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
