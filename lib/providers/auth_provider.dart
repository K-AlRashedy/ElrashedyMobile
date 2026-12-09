import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../core/storage/secure_storage.dart';
import '../models/branch_model.dart';
import '../models/nav_item_model.dart';
import '../models/user_model.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider(this._api, {AppStorage? storage}) : _storage = storage ?? AppStorage();

  final ApiClient _api;
  final AppStorage _storage;

  UserModel? _user;
  String? _token;
  String _serverUrl = '';
  List<NavGroupModel> _navGroups = [];
  Set<String> _destinations = {};
  Set<String> _permissions = {};
  int _navigationVersion = 0;
  Future<bool>? _refresh;
  List<BranchModel> _userBranches = [];
  List<BranchModel> _allBranches = [];
  bool _isLoading = false;
  String? _errorMessage;
  bool _autoLoginNetworkError = false;
  int _unreadNotificationsCount = 0;
  int _waitingTreasurySupplyCount = 0;
  int _waitingSalesSupplyCount = 0;
  int _waitingSalesConfirmCount = 0;
  int _waitingSalesEntryCount = 0;

  UserModel? get user => _user;
  String? get token => _token;
  String get serverUrl => _serverUrl;
  List<NavGroupModel> get navGroups => _navGroups;
  int get navigationVersion => _navigationVersion;
  bool allows(String destination) => _destinations.contains(destination);
  bool allowsAny(Iterable<String> destinations) => destinations.any(allows);
  bool hasPermission(String codename) =>
      _user?.isSuperuser == true || _permissions.contains('factory.$codename');
  bool get isOwner => _user?.isOwner == true || _user?.isSuperuser == true;
  bool get canAccessJprComponents =>
      _user?.canAccessJprComponents == true || _user?.isSuperuser == true;
  bool get canManageJprSettings =>
      _user?.canManageJprSettings == true ||
      isOwner ||
      hasPermission('change_branches');
  List<BranchModel> get userBranches => _userBranches;
  List<BranchModel> get allBranches => _allBranches.isNotEmpty ? _allBranches : _userBranches;
  bool get isAuthenticated => _token != null && _user != null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get autoLoginNetworkError => _autoLoginNetworkError;
  int get unreadNotificationsCount => _unreadNotificationsCount;
  int get waitingTreasurySupplyCount => _waitingTreasurySupplyCount;
  int get waitingSalesSupplyCount => _waitingSalesSupplyCount;
  int get waitingSalesConfirmCount => _waitingSalesConfirmCount;
  int get waitingSalesEntryCount => _waitingSalesEntryCount;

  static bool _isPosNavItem(NavItemModel item) {
    final url = (item.url ?? '').trim();
    final href = (item.href ?? '').trim();
    return url == 'pos' ||
        href == '/pos/' ||
        href == '/pos' ||
        href == '/factory/pos/' ||
        href == '/factory/pos' ||
        href.contains('/pos/download');
  }

  static List<NavGroupModel> filterMobileNavGroups(
    List<NavGroupModel> groups, {
    bool Function(NavItemModel)? canOpen,
  }) {
    final filtered = <NavGroupModel>[];
    for (final group in groups) {
      final items = group.items.where((item) =>
          !_isPosNavItem(item) && (canOpen?.call(item) ?? true)).toList();
      if (items.isEmpty) continue;
      final removedPos = group.items.any(_isPosNavItem);
      filtered.add(NavGroupModel(
        id: group.id,
        title: (removedPos && group.id == 'sales') ? 'المبيعات والتوصيل' : group.title,
        icon: group.icon,
        color: group.color,
        hint: (removedPos && group.id == 'sales') ? 'أوامر البيع ومناطق وعملاء التوصيل' : group.hint,
        items: items,
      ));
    }
    return filtered;
  }

  void _applySession(Map<String, dynamic> data, String token) {
    final userData = data['user'];
    if (userData is! Map<String, dynamic>) throw ApiException('بيانات المستخدم غير صالحة.');
    final wasSuperuser = _user?.isSuperuser == true;
    _token = token;
    _user = UserModel.fromJson(userData);
    _api.setToken(token);
    final rawNav = data['nav'] as List<dynamic>? ?? [];
    final groups = rawNav.whereType<Map<String, dynamic>>()
        .map(NavGroupModel.fromJson).toList();
    final rawPermissions = userData['permissions'];
    final previousPermissions = _permissions;
    const legacyPermissions = {
      'add_cashin': 'add_cashin',
      'non_pos_shifts': 'manage_sales_approval',
      'products': 'view_products',
      'addproduct': 'add_products',
      'orders': 'view_orders',
      'Rorders': 'view_orders',
      'ordersrev': 'view_orders',
      'collection': 'view_orders',
    };
    _permissions = rawPermissions is List
        ? rawPermissions.whereType<String>().toSet()
        : {
            for (final group in groups)
              for (final item in group.items)
                if (legacyPermissions[item.url] case final String permission)
                  'factory.$permission',
          };
    const protectedDestinations = {
      'safe_pending_transactions': 'view_cashin',
      'add_cashin': 'add_cashin',
      'products': 'view_products',
      'RMproducts': 'view_products',
      'addproduct': 'add_products',
      'excel': 'view_products',
      'upload': 'change_products',
      'orders': 'view_orders',
      'Rorders': 'view_orders',
      'ordersrev': 'view_orders',
      'collection': 'view_orders',
      'allorders': 'view_all_orders',
      'addorder': 'add_orders',
      'transfer': 'add_orders',
    };
    _navGroups = filterMobileNavGroups(
      groups,
      canOpen: (item) {
        if (item.url == 'executive_accounts' && !isOwner) {
          return false;
        }
        if (item.url == 'jpr_components' && !canAccessJprComponents) {
          return false;
        }
        if (item.url == 'jpr_settings' && !canManageJprSettings) {
          return false;
        }
        final permission = protectedDestinations[item.url];
        return (permission == null || hasPermission(permission)) &&
            (item.url != 'upload' || hasPermission('view_products')) &&
            (item.url != 'allorders' || hasPermission('view_orders'));
      },
    );
    final destinations = {
      for (final group in _navGroups)
        for (final item in group.items)
          if (item.url case final String destination) destination,
    };
    if (!setEquals(destinations, _destinations) ||
        !setEquals(previousPermissions, _permissions) ||
        wasSuperuser != (_user?.isSuperuser == true)) {
      _navigationVersion++;
      _destinations = destinations;
    }
    final rawBranches = data['user_branches'] as List<dynamic>? ?? data['branches'] as List<dynamic>? ?? [];
    _userBranches = rawBranches.whereType<Map<String, dynamic>>().map(BranchModel.fromJson).toList();
    final rawAll = data['all_branches'] as List<dynamic>? ?? [];
    _allBranches = rawAll.whereType<Map<String, dynamic>>().map(BranchModel.fromJson).toList();
    final rawUnread = data['unread_notifications_count'];
    if (rawUnread is int) {
      _unreadNotificationsCount = rawUnread;
    } else if (rawUnread is num) {
      _unreadNotificationsCount = rawUnread.toInt();
    }
    final rawSupply = data['executive_supply_summary'];
    if (rawSupply is Map<String, dynamic>) {
      _waitingTreasurySupplyCount = (rawSupply['waiting_treasury_count'] as num?)?.toInt() ?? 0;
      _waitingSalesSupplyCount = (rawSupply['waiting_sales_count'] as num?)?.toInt() ?? 0;
      _waitingSalesConfirmCount = (rawSupply['waiting_sales_confirm_count'] as num?)?.toInt() ?? 0;
      _waitingSalesEntryCount = (rawSupply['waiting_sales_entry_count'] as num?)?.toInt() ?? 0;
    } else {
      _waitingTreasurySupplyCount = 0;
      _waitingSalesSupplyCount = 0;
      _waitingSalesConfirmCount = 0;
      _waitingSalesEntryCount = 0;
    }
  }

  void setUnreadNotificationsCount(int count) {
    final normalized = count < 0 ? 0 : count;
    if (_unreadNotificationsCount == normalized) return;
    _unreadNotificationsCount = normalized;
    notifyListeners();
  }

  Future<void> refreshUnreadNotifications() async {
    if (!isAuthenticated || !isOwner) return;
    try {
      final data = await _api.get('/api/v1/notifications/', queryParams: {'page_size': '1'});
      if (data is Map<String, dynamic>) {
        final raw = data['unread_count'];
        if (raw is num) {
          setUnreadNotificationsCount(raw.toInt());
        }
      }
    } catch (_) {}
  }

  void _clearMemory() {
    _token = null;
    _user = null;
    _navGroups = [];
    _destinations = {};
    _permissions = {};
    _refresh = null;
    _userBranches = [];
    _allBranches = [];
    _unreadNotificationsCount = 0;
    _waitingTreasurySupplyCount = 0;
    _waitingSalesSupplyCount = 0;
    _waitingSalesConfirmCount = 0;
    _waitingSalesEntryCount = 0;
    _api.setToken(null);
  }

  void expireSession() {
    _clearMemory();
    _errorMessage = 'انتهت جلسة العمل. يرجى تسجيل الدخول مجدداً.';
    unawaited(_storage.clearToken());
    notifyListeners();
  }

  Future<bool> tryAutoLogin() async {
    _isLoading = true;
    _errorMessage = null;
    _autoLoginNetworkError = false;
    notifyListeners();
    try {
      final savedUrl = await _storage.getServerUrl();
      final savedToken = await _storage.getToken();
      if (savedToken == null || savedToken.trim().isEmpty) {
        _clearMemory();
        return false;
      }
      _serverUrl = savedUrl;
      _api.setBaseUrl(savedUrl);
      _api.setToken(savedToken);
      final data = await _api.get('/api/v1/bootstrap/');
      if (data is! Map<String, dynamic>) throw ApiException('استجابة غير متوقعة من السيرفر.');
      _applySession(data, savedToken);
      return true;
    } on ApiException catch (error) {
      _clearMemory();
      if (error.isUnauthorized) {
        await _storage.clearToken();
      } else {
        _autoLoginNetworkError = true;
        _errorMessage = error.message;
      }
      return false;
    } catch (e) {
      _clearMemory();
      _autoLoginNetworkError = true;
      _errorMessage = 'تعذر الاتصال بالسيرفر حالياً.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> refreshSession() {
    if (_refresh case final pending?) return pending;
    final operation = _refreshSession();
    _refresh = operation;
    return operation.whenComplete(() {
      if (identical(_refresh, operation)) _refresh = null;
    });
  }

  Future<bool> _refreshSession() async {
    final token = _token;
    if (token == null) return false;
    try {
      final data = await _api.get('/api/v1/bootstrap/');
      if (_token != token || data is! Map<String, dynamic>) return false;
      _applySession(data, token);
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (_token == token && error.isUnauthorized) expireSession();
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> login({
    required String serverUrl,
    required String username,
    required String password,
    String? deviceName,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    _autoLoginNetworkError = false;
    notifyListeners();
    try {
      _api.setToken(null);
      _api.setBaseUrl(serverUrl);
      final response = await _api.post('/api/v1/auth/login/', body: {
        'username': username.trim(),
        'password': password,
        'device_name': deviceName ?? 'ElRashedy OS',
      });
      if (response is! Map<String, dynamic>) throw ApiException('استجابة غير متوقعة من السيرفر.');
      final token = response['token'];
      if (token is! String || token.trim().isEmpty) throw ApiException('رمز الجلسة غير صالح.');
      final normalizedUrl = _api.baseUrl;
      await _storage.saveServerUrl(normalizedUrl);
      await _storage.saveToken(token);
      await _storage.saveLastUsername(username.trim());
      _serverUrl = normalizedUrl;
      _applySession(response, token);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (error) {
      _api.setToken(null);
      _errorMessage = error.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> setServerUrl(String url, {bool resetSession = false}) async {
    final normalized = _api.normalizeServerUrl(url);
    _serverUrl = normalized;
    _api.setBaseUrl(normalized);
    await _storage.saveServerUrl(normalized);
    if (resetSession) {
      _clearMemory();
      await _storage.clearToken();
    }
    notifyListeners();
  }

  Future<void> logout() async {
    final revoke = _token == null
        ? null
        : _api.post('/api/v1/auth/logout/', timeout: const Duration(seconds: 4))
            .then<void>((_) {}, onError: (Object _) {});
    _clearMemory();
    _errorMessage = null;
    _autoLoginNetworkError = false;
    await _storage.clearToken();
    notifyListeners();
    await revoke;
  }
}
