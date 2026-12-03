import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/constants/config.dart';

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  Future<void> _contactPrivacy(BuildContext context) async {
    final address = Uri(
      scheme: 'mailto',
      path: AppConfig.privacyEmail,
      query:
          'subject=${Uri.encodeComponent('ElRashedy OS | طلب خصوصية أو حذف حساب')}',
    );
    try {
      if (await launchUrl(address, mode: LaunchMode.externalApplication))
        return;
    } catch (_) {}
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('راسل ${AppConfig.privacyEmail}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const sections = [
      (
        'الحساب والاتصال',
        'يستخدم الرشيدي OS الحساب الذي تخصصه لك جهة العمل. تُرسل بيانات تسجيل الدخول إلى خادم النظام الذي تتصل به للتحقق من الحساب وصلاحياته. تستخدم نسخة Google Play اتصال HTTPS.',
      ),
      (
        'بيانات التشغيل',
        'يقرأ التطبيق ويرسل إلى خادم النظام البيانات اللازمة للعمل المصرح به، مثل بيانات الفروع والأصناف والطلبات والمخزون. قد تشمل الوظائف المصرح بها بيانات الموردين والعملاء والموظفين والحضور والرواتب.',
      ),
      (
        'البيانات على الجهاز',
        'يحفظ التطبيق رمز الجلسة في التخزين الآمن. يزيل تسجيل الخروج الرمز من الجهاز. يحتفظ التطبيق بعنوان الخادم وآخر اسم مستخدم لتسهيل الدخول، ويمكن مسحهما من إعدادات التطبيق في نظام الجهاز.',
      ),
      (
        'الاحتفاظ بالبيانات وطلبات الحذف',
        'تدير جهة العمل حسابات العمل وسجلات ERP وتحدد مدة الاحتفاظ حسب الحاجة التشغيلية ومتطلبات الأمان والالتزامات النظامية. لطلب الوصول إلى بياناتك أو تصحيحها أو حذف حسابك والبيانات المرتبطة به، اذكر اسم المستخدم وجهة العمل. تُراجع جهة العمل الطلب بعد التحقق من الهوية.',
      ),
      (
        'مَن يمكنه الاطلاع',
        'تُتاح البيانات للمستخدمين المخوّلين لدى جهة العمل حسب الصلاحيات. يعالج مزود استضافة خادم ERP البيانات بالقدر اللازم لتشغيل الخدمة.',
      ),
    ];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('سياسة الخصوصية')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(AppConfig.appName, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 16),
                for (final (title, description) in sections) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleMedium),
                          const SizedBox(height: 6),
                          Text(description),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const SelectableText(
                  AppConfig.privacyEmail,
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: () => _contactPrivacy(context),
                  icon: const Icon(Icons.mail_outline_rounded),
                  label: const Text('استفسار أو طلب حذف الحساب'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
