import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/colors.dart';
import '../../core/network/api_client.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/app_feedback.dart';
import '../../widgets/async_views.dart';
import '../sales/sales_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _counts = {};
  bool _loading = true;
  bool _markingAll = false;
  String? _error;
  String _filter = 'all';

  ApiClient get _api => context.read<ApiClient>();

  static const _filters = <(String, String)>[
    ('all', 'الكل'),
    ('unread', 'غير مقروء'),
    ('sales_deficit', 'عجز'),
    ('sales_surplus', 'زيادة'),
    ('sales_rejected', 'مرفوض'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final params = <String, dynamic>{'page_size': '100'};
      if (_filter == 'unread') {
        params['unread'] = '1';
      } else if (_filter != 'all') {
        params['category'] = _filter;
      }
      final res = await _api.get('/api/v1/notifications/', queryParams: params);
      if (res is Map<String, dynamic> && mounted) {
        final raw = res['results'] as List<dynamic>? ?? [];
        final unread = (res['unread_count'] as num?)?.toInt() ?? 0;
        context.read<AuthProvider>().setUnreadNotificationsCount(unread);
        setState(() {
          _items
            ..clear()
            ..addAll(raw.whereType<Map<String, dynamic>>());
          _counts = (res['counts'] as Map<String, dynamic>?) ?? {};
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

  Future<void> _markAllRead() async {
    setState(() => _markingAll = true);
    try {
      await _api.post('/api/v1/notifications/read-all/', body: const {});
      if (!mounted) return;
      context.read<AuthProvider>().setUnreadNotificationsCount(0);
      AppFeedback.showSuccess(context, 'تم تحديد جميع الإشعارات كمقروءة.');
      await _load();
    } catch (e) {
      if (mounted) AppFeedback.showError(context, e.toString());
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  Future<void> _openNotification(Map<String, dynamic> item) async {
    final id = item['id'];
    final isRead = item['is_read'] == true;
    final orderId = item['selling_order_id'];

    if (!isRead && id is int) {
      try {
        final res = await _api.post('/api/v1/notifications/$id/read/', body: const {});
        if (res is Map<String, dynamic> && mounted) {
          final unread = (res['unread_count'] as num?)?.toInt();
          if (unread != null) {
            context.read<AuthProvider>().setUnreadNotificationsCount(unread);
          }
          setState(() => item['is_read'] = true);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    if (orderId is int) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SalesScreen(initialOrderId: orderId),
        ),
      );
      if (mounted) unawaitedLoad();
    }
  }

  void unawaitedLoad() {
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final unread = context.watch<AuthProvider>().unreadNotificationsCount;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('إشعارات الإدارة العليا'),
        actions: [
          if (unread > 0)
            TextButton.icon(
              onPressed: _markingAll ? null : _markAllRead,
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: const Text('تحديد الكل كمقروء'),
            ),
          IconButton(
            onPressed: _load,
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (key, label) in _filters) ...[
                    FilterChip(
                      selected: _filter == key,
                      label: Text(
                        _counts[key] != null ? '$label (${_counts[key]})' : label,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w700,
                          color: _filter == key ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                      selectedColor: AppColors.primaryDark,
                      backgroundColor: AppColors.surfaceMuted,
                      checkmarkColor: Colors.white,
                      onSelected: (_) {
                        setState(() => _filter = key);
                        _load();
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const AppLoadingView(message: 'جاري تحميل الإشعارات...')
                : _error != null
                    ? AppErrorView(message: _error!, onRetry: _load)
                    : _items.isEmpty
                        ? const AppEmptyView(
                            title: 'لا توجد إشعارات حالياً',
                            icon: Icons.notifications_none_rounded,
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: _items.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (ctx, i) {
                                final item = _items[i];
                                final isRead = item['is_read'] == true;
                                final severity = item['severity']?.toString() ?? 'warning';
                                final isDanger = severity == 'danger';
                                final accent = isDanger ? AppColors.error : AppColors.warning;
                                final createdRaw = item['created_at']?.toString() ?? '';
                                final createdShort = createdRaw.length >= 16
                                    ? createdRaw.substring(0, 16).replaceFirst('T', ' ')
                                    : createdRaw;

                                return InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _openNotification(item),
                                  child: Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: isRead ? Colors.white : const Color(0xFFFFFBEB),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isRead ? AppColors.border : const Color(0xFFFCD34D),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color: accent.withValues(alpha: 0.12),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Icon(
                                                item['category'] == 'sales_surplus'
                                                    ? Icons.trending_up_rounded
                                                    : item['category'] == 'sales_rejected'
                                                        ? Icons.block_rounded
                                                        : Icons.warning_amber_rounded,
                                                color: accent,
                                                size: 20,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          item['title']?.toString() ?? '',
                                                          style: const TextStyle(
                                                            fontFamily: 'Cairo',
                                                            fontSize: 14,
                                                            fontWeight: FontWeight.bold,
                                                          ),
                                                        ),
                                                      ),
                                                      if (!isRead)
                                                        Container(
                                                          width: 9,
                                                          height: 9,
                                                          decoration: const BoxDecoration(
                                                            color: AppColors.error,
                                                            shape: BoxShape.circle,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                  Text(
                                                    '${item['category_display'] ?? ''} • $createdShort',
                                                    style: TextStyle(
                                                      fontFamily: 'Cairo',
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: accent,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          item['message']?.toString() ?? '',
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12.5,
                                            height: 1.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                        if (item['selling_order_id'] != null) ...[
                                          const SizedBox(height: 8),
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.end,
                                            children: [
                                              Text(
                                                'عرض أمر البيع #${item['selling_order_id']}',
                                                style: const TextStyle(
                                                  fontFamily: 'Cairo',
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: AppColors.primary),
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
      ),
    );
  }
}
