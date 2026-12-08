import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants/colors.dart';
import '../core/constants/config.dart';
import '../core/layout.dart';
import '../core/navigation/mobile_router.dart';
import '../core/network/api_client.dart';
import '../core/services/app_update_service.dart';
import '../models/nav_item_model.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../widgets/app_feedback.dart';
import '../widgets/os_brand.dart';
import 'notifications/notifications_screen.dart';
import 'safe/safe_screen.dart';
import 'sales/sales_screen.dart';
import 'settings/settings_screen.dart';

class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  int _page = 0;
  String? _groupId;
  String _query = '';
  AppUpdateInfo? _availableUpdate;
  bool _updateBannerDismissed = false;
  bool _updatePromptShown = false;
  DateTime? _lastUpdateCheckAt;

  static const _labels = ['الرئيسية', 'الأقسام', 'حسابي'];
  static const _icons = [
    Icons.home_outlined,
    Icons.grid_view_outlined,
    Icons.person_outline_rounded,
  ];
  static const _selectedIcons = [
    Icons.home_rounded,
    Icons.grid_view_rounded,
    Icons.person_rounded,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_checkUpdate());
    });
  }

  Future<void> _checkUpdate({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastUpdateCheckAt != null &&
        now.difference(_lastUpdateCheckAt!) < const Duration(minutes: 30)) {
      return;
    }
    _lastUpdateCheckAt = now;
    final update =
        await AppUpdateService.checkForUpdate(context.read<ApiClient>());
    if (!mounted || update == null) return;
    setState(() {
      _availableUpdate = update.hasUpdate ? update : null;
      if (!update.hasUpdate) _updateBannerDismissed = false;
    });
    if (update.hasUpdate && !_updatePromptShown) {
      _updatePromptShown = true;
      AppUpdateService.showUpdatePrompt(context, update);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final auth = context.read<AuthProvider>();
      unawaited(auth.refreshSession());
      unawaited(auth.refreshUnreadNotifications());
      unawaited(_checkUpdate());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  void _selectPage(int page, {String? group}) {
    FocusScope.of(context).unfocus();
    _search.clear();
    setState(() {
      _page = page;
      _groupId = group;
      _query = '';
    });
  }

  Future<void> _refreshAccess() async {
    final auth = context.read<AuthProvider>();
    final refreshed = await auth.refreshSession();
    unawaited(auth.refreshUnreadNotifications());
    if (!refreshed && mounted && auth.isAuthenticated) {
      AppFeedback.showError(context, 'تعذر تحديث الأقسام. حاول مرة أخرى.');
    }
  }

  Future<void> _openNotifications() async {
    final auth = context.read<AuthProvider>();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()),
    );
    if (mounted) {
      unawaited(auth.refreshUnreadNotifications());
    }
  }

  Widget _notificationBellButton(int unreadCount) {
    return IconButton(
      onPressed: _openNotifications,
      tooltip: 'الإشعارات',
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.notifications_outlined),
          if (unreadCount > 0)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
                decoration: BoxDecoration(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  unreadCount > 99 ? '99+' : '$unreadCount',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _executiveAlertsBanner(int unreadCount) {
    return InkWell(
      onTap: _openNotifications,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.dangerSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.notification_important_rounded, color: AppColors.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'لديك $unreadCount إشعار غير مقروء حول فروقات أو رفض أوامر البيع — اضغط للمراجعة',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.error,
                ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.error, textDirection: TextDirection.rtl),
          ],
        ),
      ),
    );
  }

  Widget _executiveSupplyOverview(AuthProvider auth) {
    final canOpenTreasury = auth.user?.isSuperuser == true ||
        auth.allows('safe_pending_transactions') ||
        auth.hasPermission('view_cashin') ||
        auth.hasPermission('change_cashin');
    final canOpenSales = auth.user?.isSuperuser == true ||
        auth.allows('selling_orders') ||
        auth.hasPermission('view_selling_orders') ||
        auth.hasPermission('manage_sales_approval') ||
        auth.hasPermission('review_selling_orders');

    Future<void> openTreasury() async {
      if (!canOpenTreasury) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SafeScreen(initialTab: 0)),
      );
      if (mounted) unawaited(auth.refreshSession());
    }

    Future<void> openSales() async {
      if (!canOpenSales) return;
      final tab = auth.waitingSalesConfirmCount > 0
          ? 1
          : (auth.waitingSalesEntryCount > 0 ? 2 : 1);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SalesScreen(initialTab: tab)),
      );
      if (mounted) unawaited(auth.refreshSession());
    }

    final treasuryCount = auth.waitingTreasurySupplyCount;
    final salesCount = auth.waitingSalesSupplyCount;
    final salesSub = salesCount > 0
        ? 'تأكيد: ${auth.waitingSalesConfirmCount} · بدون POS: ${auth.waitingSalesEntryCount}'
        : 'بانتظار مراجعة أو تأكيد المبيعات';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('بانتظار إجراءك'),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _SupplyPendingCard(
                icon: Icons.account_balance_wallet_rounded,
                count: treasuryCount,
                title: 'أوامر التوريد المعلقة على الخزينة',
                subtitle: 'بانتظار اعتماد الخزينة',
                accentColor: AppColors.warning,
                onTap: canOpenTreasury ? openTreasury : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SupplyPendingCard(
                icon: Icons.point_of_sale_rounded,
                count: salesCount,
                title: 'أوامر التوريد المعلقة على المبيعات',
                subtitle: salesSub,
                accentColor: salesCount > 0 ? AppColors.error : AppColors.info,
                onTap: canOpenSales ? openSales : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _logout() async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: 'تسجيل الخروج',
      message: 'هل تريد إنهاء الجلسة الحالية؟',
      confirmLabel: 'خروج',
      isDestructive: true,
    );
    if (confirmed && mounted) await context.read<AuthProvider>().logout();
  }

  void _open(NavItemModel item) {
    FocusScope.of(context).unfocus();
    MobileRouter.openNavItem(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final groups = auth.navGroups;
    final user = auth.user;
    if (user == null) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final tablet = usesTabletLayout(context, constraints.maxWidth);
        final workspace = _workspace(groups, user, tablet: tablet);
        return Scaffold(
          appBar: tablet
              ? null
              : AppBar(
                  title: const _Wordmark(),
                  actions: _page == 2
                      ? (auth.isOwner ? [_notificationBellButton(auth.unreadNotificationsCount), const SizedBox(width: 8)] : null)
                      : [
                          if (auth.isOwner) _notificationBellButton(auth.unreadNotificationsCount),
                          IconButton(
                            onPressed: _refreshAccess,
                            tooltip: 'تحديث الأقسام',
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                          const SizedBox(width: 8),
                        ],
                ),
          body: tablet
              ? SafeArea(
                  child: Row(
                    children: [
                      SizedBox(
                        width: constraints.maxWidth >= 960 ? 244 : 196,
                        child: _sidebar(groups),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: workspace),
                    ],
                  ),
                )
              : SafeArea(top: false, bottom: false, child: workspace),
          bottomNavigationBar: tablet
              ? null
              : DecoratedBox(
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.border)),
                  ),
                  child: NavigationBar(
                    backgroundColor: AppColors.surface,
                    indicatorColor: AppColors.primaryLight,
                    height: 66,
                    selectedIndex: _page,
                    onDestinationSelected: _selectPage,
                    destinations: List.generate(
                      _labels.length,
                      (index) => NavigationDestination(
                        icon: Icon(_icons[index]),
                        selectedIcon: Icon(_selectedIcons[index],
                            color: AppColors.primaryDark),
                        label: _labels[index],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _sidebar(List<NavGroupModel> groups) {
    return Material(
      color: AppColors.surface,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
        children: [
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6), child: _Wordmark()),
          const SizedBox(height: 24),
          for (var index = 0; index < _labels.length; index++)
            _sidebarTile(
              label: _labels[index],
              icon: _icons[index],
              selected: _page == index && _groupId == null,
              onTap: () => _selectPage(index),
            ),
          if (groups.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(),
            ),
            for (final group in groups)
              _sidebarTile(
                label: group.title,
                icon: group.iconData,
                selected: _page == 1 && _groupId == group.id,
                onTap: () => _selectPage(1, group: group.id),
              ),
          ],
        ],
      ),
    );
  }

  Widget _sidebarTile({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      minTileHeight: 48,
      horizontalTitleGap: 10,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      selected: selected,
      selectedColor: AppColors.primaryDark,
      selectedTileColor: AppColors.primaryLight,
      leading: Icon(icon, size: 20),
      title: Text(label,
          style: TextStyle(
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
      onTap: onTap,
    );
  }

  Widget _workspace(List<NavGroupModel> groups, UserModel user,
      {required bool tablet}) {
    final visible = _filtered(groups);
    final quick = [
      for (final group in groups)
        ...group.items.where((item) => item.quick).map((item) => (group, item)),
    ].take(tablet ? 8 : 4);
    final title = _labels[_page];
    return RefreshIndicator(
      onRefresh: _refreshAccess,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            key: PageStorageKey((_page, _groupId)),
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
                tablet ? 28 : 16, tablet ? 22 : 14, tablet ? 28 : 16, 24),
            children: [
              if (tablet) ...[
                Row(
                  children: [
                    Expanded(child: _heading(title)),
                    if (context.watch<AuthProvider>().isOwner)
                      _notificationBellButton(context.watch<AuthProvider>().unreadNotificationsCount),
                    if (_page != 2)
                      IconButton(
                        onPressed: _refreshAccess,
                        tooltip: 'تحديث الأقسام',
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
              ],
              if (_page == 0) ...[
                if (context.watch<AuthProvider>().isOwner &&
                    context.watch<AuthProvider>().unreadNotificationsCount > 0) ...[
                  _executiveAlertsBanner(context.watch<AuthProvider>().unreadNotificationsCount),
                  const SizedBox(height: 12),
                ],
                if (_availableUpdate?.hasUpdate == true &&
                    !_updateBannerDismissed) ...[
                  _updateBanner(_availableUpdate!),
                  const SizedBox(height: 12),
                ],
                _hero(user),
                if (context.watch<AuthProvider>().isOwner) ...[
                  const SizedBox(height: 16),
                  _executiveSupplyOverview(context.watch<AuthProvider>()),
                ],
                if (quick.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _heading('إجراءات سريعة'),
                  const SizedBox(height: 12),
                  _tiles(
                    minWidth: 150,
                    maxColumns: tablet ? 4 : 2,
                    children: [
                      for (final (group, item) in quick)
                        _actionTile(item, group.resolvedColor),
                    ],
                  ),
                ],
                const SizedBox(height: 22),
                _heading('الأقسام'),
                const SizedBox(height: 12),
                if (groups.isEmpty) _empty('لا توجد أقسام متاحة لحسابك.'),
                if (groups.isNotEmpty) _groupTiles(groups, tablet),
              ],
              if (_page == 1) ...[
                if (_groupId == null)
                  TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value.trim()),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'ابحث عن قسم أو إجراء',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'مسح البحث',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  )
                else
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () => _selectPage(1),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: const Text('كل الأقسام'),
                    ),
                  ),
                const SizedBox(height: 16),
                if (visible.isEmpty)
                  _empty(_query.isEmpty
                      ? 'لا توجد أقسام متاحة.'
                      : 'لا توجد نتائج مطابقة للبحث.'),
                if (_query.isEmpty && _groupId == null)
                  _groupTiles(groups, tablet)
                else
                  for (final (group, items) in visible) ...[
                    _heading(group.title),
                    const SizedBox(height: 10),
                    _tiles(
                      minWidth: 210,
                      maxColumns: tablet ? 3 : 1,
                      children: [
                        for (final item in items)
                          _actionTile(item, group.resolvedColor)
                      ],
                    ),
                    const SizedBox(height: 20),
                  ],
              ],
              if (_page == 2) ...[
                _hero(user),
                const SizedBox(height: 20),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.tune_rounded),
                        title: const Text('إعدادات التطبيق والتحديثات'),
                        trailing: const Icon(Icons.chevron_right_rounded,
                            textDirection: TextDirection.rtl),
                        onTap: () =>
                            Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => const SettingsScreen(),
                        )),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.logout_rounded,
                            color: AppColors.error),
                        title: const Text('تسجيل الخروج',
                            style: TextStyle(color: AppColors.error)),
                        onTap: _logout,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<(NavGroupModel, List<NavItemModel>)> _filtered(
      List<NavGroupModel> groups) {
    final query = _query.toLowerCase();
    final result = <(NavGroupModel, List<NavItemModel>)>[];
    for (final group in groups) {
      if (_groupId != null && _groupId != group.id) continue;
      final groupMatches = group.title.toLowerCase().contains(query) ||
          group.hint.toLowerCase().contains(query);
      final items = groupMatches
          ? group.items
          : group.items
              .where((item) =>
                  item.title.toLowerCase().contains(query) ||
                  (item.url ?? '').toLowerCase().contains(query))
              .toList();
      if (items.isNotEmpty) result.add((group, items));
    }
    return result;
  }

  Widget _updateBanner(AppUpdateInfo update) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.system_update_rounded,
                color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: () => AppUpdateService.showUpdatePrompt(context, update),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تحديث جديد متوفر (${update.latestVersion})',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryDark,
                    ),
                  ),
                  const Text(
                    'اضغط هنا لتحديث التطبيق والانتقال إلى Google Play',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () => AppUpdateService.openStoreUpdate(update),
            child: const Text(
              'تحديث',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (!update.forceUpdate)
            IconButton(
              icon: const Icon(Icons.close_rounded,
                  size: 18, color: AppColors.textMuted),
              tooltip: 'إخفاء',
              onPressed: () => setState(() => _updateBannerDismissed = true),
            ),
        ],
      ),
    );
  }

  Widget _hero(UserModel user) {
    final theme = Theme.of(context);
    return OsGreenPanel(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _page == 2 ? user.name : 'أهلاً، ${user.name}',
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.storefront_outlined,
                      size: 18, color: AppColors.primaryAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      user.branchName,
                      style: const TextStyle(
                          color: AppColors.primaryAccent,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(String text) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .titleLarge
            ?.copyWith(fontWeight: FontWeight.w900),
      );

  Widget _empty(String text) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(text,
              style: const TextStyle(color: AppColors.textSecondary)),
        ),
      );

  Widget _groupTiles(List<NavGroupModel> groups, bool tablet) => _tiles(
        minWidth: 210,
        maxColumns: tablet ? 3 : 1,
        children: [
          for (final group in groups)
            _WorkspaceTile(
              icon: group.iconData,
              color: group.resolvedColor,
              title: group.title,
              onTap: () => _selectPage(1, group: group.id),
              showArrow: true,
            ),
        ],
      );

  Widget _actionTile(NavItemModel item, Color color) => _WorkspaceTile(
        icon: item.iconData,
        color: color,
        title: item.title,
        onTap: () => _open(item),
      );

  Widget _tiles({
    required double minWidth,
    required int maxColumns,
    required List<Widget> children,
  }) =>
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
              .floor()
              .clamp(1, maxColumns);
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children) SizedBox(width: width, child: child)
            ],
          );
        },
      );
}

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.showArrow = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onTap;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 66),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: SizedBox.square(
                      dimension: 38, child: Icon(icon, color: color, size: 20)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800, height: 1.5),
                  ),
                ),
                if (showArrow)
                  const Icon(Icons.chevron_right_rounded,
                      textDirection: TextDirection.rtl,
                      color: AppColors.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        OsMark(size: 38),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            AppConfig.appName,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _SupplyPendingCard extends StatelessWidget {
  const _SupplyPendingCard({
    required this.icon,
    required this.count,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    this.onTap,
  });

  final IconData icon;
  final int count;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = count > 0;
    final highlightColor = active ? accentColor : AppColors.textMuted;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: active ? accentColor.withValues(alpha: 0.35) : AppColors.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: highlightColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(icon, color: highlightColor, size: 20),
                  ),
                  const Spacer(),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: highlightColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  height: 1.35,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
