import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/constants/colors.dart';
import '../core/constants/config.dart';
import '../core/layout.dart';
import '../core/network/api_client.dart';
import '../core/storage/secure_storage.dart';
import '../providers/auth_provider.dart';
import '../widgets/os_brand.dart';
import 'settings/privacy_screen.dart';

class ServerLoginScreen extends StatefulWidget {
  const ServerLoginScreen({super.key});

  @override
  State<ServerLoginScreen> createState() => _ServerLoginScreenState();
}

class _ServerLoginScreenState extends State<ServerLoginScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _storage = AppStorage();
  String _server = AppConfig.defaultServerUrl;
  bool _ready = false;
  bool _hiddenPassword = true;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    try {
      final savedServer = await _storage.getServerUrl();
      final savedUser = await _storage.getLastUsername();
      if (!mounted) return;
      _server = savedServer;
      if (_username.text.isEmpty) _username.text = savedUser ?? '';
    } catch (_) {
      _server = AppConfig.defaultServerUrl;
    } finally {
      if (mounted) setState(() => _ready = true);
    }
  }

  Future<void> _signIn() async {
    final auth = context.read<AuthProvider>();
    if (!_ready || auth.isLoading || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final success = await auth.login(
      serverUrl: _server,
      username: _username.text,
      password: _password.text,
    );
    if (success) TextInput.finishAutofillContext();
  }

  Future<void> _openServerSettings() async {
    FocusScope.of(context).unfocus();
    final server = await showDialog<String>(
      context: context,
      builder: (_) => _ServerSettingsDialog(
        initialAddress: _server,
        api: context.read<ApiClient>(),
      ),
    );
    if (server == null || !mounted) return;
    setState(() => _server = server);
    await context.read<AuthProvider>().setServerUrl(server);
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isLoading;
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tablet = usesTabletLayout(context, constraints.maxWidth);
            final padding = tablet ? 32.0 : 16.0;
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.all(padding),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - padding * 2)
                      .clamp(0.0, double.infinity),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: tablet ? 980 : 448),
                    child: Flex(
                      direction: tablet ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (tablet)
                          const Expanded(child: OsBrandPanel(expanded: true))
                        else
                          const SizedBox(
                              width: double.infinity, child: OsBrandPanel()),
                        SizedBox(
                            width: tablet ? 24 : 0, height: tablet ? 0 : 16),
                        if (tablet)
                          Expanded(
                            child: _loginCard(theme, busy, auth.errorMessage),
                          )
                        else
                          _loginCard(theme, busy, auth.errorMessage),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _loginCard(ThemeData theme, bool busy, String? error) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'تسجيل الدخول',
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'خيارات تسجيل الدخول',
                      enabled: _ready && !busy,
                      icon: const Icon(Icons.more_horiz_rounded),
                      onSelected: (option) {
                        if (option == 'server') {
                          _openServerSettings();
                        } else {
                          Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => const PrivacyScreen(),
                          ));
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'server',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.dns_outlined),
                            title: Text('إعدادات السيرفر'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'privacy',
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.privacy_tip_outlined),
                            title: Text('سياسة الخصوصية'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _username,
                  enabled: !busy,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.username],
                  onFieldSubmitted: (_) => _passwordFocus.requestFocus(),
                  validator: (value) => value?.trim().isNotEmpty == true
                      ? null
                      : 'أدخل اسم المستخدم',
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password,
                  focusNode: _passwordFocus,
                  enabled: !busy,
                  obscureText: _hiddenPassword,
                  textInputAction: TextInputAction.go,
                  autofillHints: const [AutofillHints.password],
                  autocorrect: false,
                  enableSuggestions: false,
                  onFieldSubmitted: (_) => _signIn(),
                  validator: (value) =>
                      value?.isNotEmpty == true ? null : 'أدخل كلمة المرور',
                  decoration: InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: _hiddenPassword
                          ? 'إظهار كلمة المرور'
                          : 'إخفاء كلمة المرور',
                      onPressed: () =>
                          setState(() => _hiddenPassword = !_hiddenPassword),
                      icon: Icon(_hiddenPassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(error,
                        style: const TextStyle(color: AppColors.error)),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _ready && !busy ? _signIn : null,
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(48, 54)),
                  child: busy
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('دخول'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServerSettingsDialog extends StatefulWidget {
  const _ServerSettingsDialog(
      {required this.initialAddress, required this.api});

  final String initialAddress;
  final ApiClient api;

  @override
  State<_ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<_ServerSettingsDialog> {
  late final TextEditingController _address =
      TextEditingController(text: widget.initialAddress);
  final _form = GlobalKey<FormState>();
  bool _testing = false;
  bool? _reachable;

  String? _validate(String? value) {
    try {
      widget.api.normalizeServerUrl(value ?? '');
      return null;
    } on ApiException catch (error) {
      return error.message;
    }
  }

  Future<void> _test() async {
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _reachable = null;
    });
    final reachable = await widget.api.pingServer(_address.text);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _reachable = reachable;
    });
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إعدادات السيرفر'),
      scrollable: true,
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _address,
              enabled: !_testing,
              validator: _validate,
              onChanged: (_) {
                if (_reachable != null) setState(() => _reachable = null);
              },
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'عنوان السيرفر'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _testing ? null : _test,
              child: Text(_testing ? 'جاري اختبار الاتصال…' : 'اختبار الاتصال'),
            ),
            if (_reachable != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _reachable!
                      ? 'تم الاتصال بالسيرفر'
                      : 'تعذر الوصول إلى السيرفر',
                  style: TextStyle(
                      color: _reachable! ? AppColors.primary : AppColors.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء')),
        FilledButton(
          onPressed: _testing
              ? null
              : () {
                  if (_form.currentState!.validate()) {
                    Navigator.pop(
                        context, widget.api.normalizeServerUrl(_address.text));
                  }
                },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
