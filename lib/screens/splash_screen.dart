import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/constants/config.dart';
import '../providers/auth_provider.dart';
import '../widgets/os_brand.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String? _networkError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkSession();
    });
  }

  Future<void> _checkSession() async {
    setState(() => _networkError = null);
    final auth = context.read<AuthProvider>();
    await auth.tryAutoLogin();
    if (!mounted) return;
    if (auth.autoLoginNetworkError) {
      setState(
          () => _networkError = auth.errorMessage ?? 'تعذر الاتصال بالسيرفر.');
    } else {
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: OsMark(size: 96)),
                  const SizedBox(height: 18),
                  Text(
                    AppConfig.appName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 20),
                  if (_networkError == null)
                    const Center(child: CircularProgressIndicator())
                  else ...[
                    Text(_networkError!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(
                        onPressed: _checkSession,
                        child: const Text('إعادة المحاولة')),
                    TextButton(
                        onPressed: widget.onFinished,
                        child: const Text('تسجيل الدخول')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
