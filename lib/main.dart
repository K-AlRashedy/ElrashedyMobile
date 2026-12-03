import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/constants/config.dart';
import 'core/network/api_client.dart';
import 'core/theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/order_provider.dart';
import 'screens/home_dashboard_screen.dart';
import 'screens/server_login_screen.dart';
import 'screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final apiClient = ApiClient(
    requireHttps: AppConfig.isAndroid && !kDebugMode,
  );
  final authProvider = AuthProvider(apiClient);
  apiClient.onUnauthorized = authProvider.expireSession;

  runApp(
    MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: apiClient),
        ChangeNotifierProvider<AuthProvider>.value(value: authProvider),
      ],
      child: const ElrashedyErpApp(),
    ),
  );
}

class ElrashedyErpApp extends StatefulWidget {
  const ElrashedyErpApp({super.key});

  @override
  State<ElrashedyErpApp> createState() => _ElrashedyErpAppState();
}

class _ElrashedyErpAppState extends State<ElrashedyErpApp> {
  bool _restored = false;

  @override
  Widget build(BuildContext context) {
    final (userId, accessVersion) = context.select<AuthProvider, (int?, int)>(
      (auth) => _restored ? (auth.user?.id, auth.navigationVersion) : (null, 0),
    );
    final sessionKey = ValueKey((_restored, userId, accessVersion));

    return ChangeNotifierProvider(
      key: sessionKey,
      create: (context) {
        final auth = context.read<AuthProvider>();
        return OrderProvider(
          context.read<ApiClient>(),
          canBrowseCatalog: auth.hasPermission('view_products'),
          canSeeOrderHistory: auth.hasPermission('view_orders'),
        );
      },
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: const Locale('ar', 'EG'),
        supportedLocales: const [Locale('ar', 'EG'), Locale('en', 'US')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: !_restored
            ? SplashScreen(onFinished: () => setState(() => _restored = true))
            : userId == null
                ? const ServerLoginScreen()
                : const HomeDashboardScreen(),
      ),
    );
  }
}
