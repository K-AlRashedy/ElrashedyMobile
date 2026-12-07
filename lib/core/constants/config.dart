import 'package:flutter/foundation.dart';

class AppConfig {
  /// Default production server URL
  static const String defaultServerUrl =
      'https://elrashedy-a3e1faf0d324.herokuapp.com';

  static const String appName = 'الرشيدي OS';
  static const String englishAppName = 'ElRashedy OS';
  static const String version =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.6.0');
  static const int buildNumber =
      int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 2050);
  static const String androidPackageId = 'com.elrashedy.elrashedyos';
  static const String privacyEmail = 'kamelmalrashedy@gmail.com';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=$androidPackageId';
  static const int defaultTimeoutSeconds = 30;

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
