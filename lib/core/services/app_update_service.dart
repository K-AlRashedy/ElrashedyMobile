import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/colors.dart';
import '../constants/config.dart';
import '../network/api_client.dart';

class AppUpdateInfo {
  final String latestVersion;
  final int latestBuild;
  final String minVersion;
  final String releaseNotes;
  final String playStoreUrl;
  final String iosUrl;
  final bool hasUpdate;
  final bool forceUpdate;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.minVersion,
    required this.releaseNotes,
    required this.playStoreUrl,
    required this.iosUrl,
    required this.hasUpdate,
    required this.forceUpdate,
  });

  String get displayVersion =>
      latestBuild > 0 ? '$latestVersion ($latestBuild)' : latestVersion;
}

class AppUpdateService {
  static const String currentVersion = AppConfig.version;
  static const int currentBuild = AppConfig.buildNumber;

  /// Pure helper comparing semantic version + build number.
  static bool isNewerRelease({
    required String latestVersion,
    required int latestBuild,
    required String currentVersion,
    required int currentBuild,
  }) {
    final cmp = _compareVersions(latestVersion, currentVersion);
    if (cmp > 0) return true;
    if (cmp < 0) return false;
    return latestBuild > 0 && currentBuild > 0 && latestBuild > currentBuild;
  }

  /// Checks if a newer version is available on the server.
  static Future<AppUpdateInfo?> checkForUpdate(
    ApiClient api, {
    String? installedVersion,
    int? installedBuild,
  }) async {
    final curVer = installedVersion ?? currentVersion;
    final curBuild = installedBuild ?? currentBuild;
    try {
      final res = await api.get('/api/v1/app/version/');
      if (res is Map<String, dynamic> && res['ok'] == true) {
        final latest = res['latest_version']?.toString().trim() ?? curVer;
        final latestBuild = int.tryParse('${res['latest_build'] ?? 0}') ?? 0;
        final minV = res['min_version']?.toString().trim() ?? curVer;
        final notes =
            res['release_notes']?.toString() ?? 'تحسينات عامة ومزايا جديدة على التطبيق.';
        final playUrl =
            (res['play_store_url']?.toString().trim() ?? '').isNotEmpty
                ? res['play_store_url'].toString().trim()
                : AppConfig.playStoreUrl;
        final iUrl = res['ios_url']?.toString().trim() ?? '';

        final hasUpdate = isNewerRelease(
          latestVersion: latest,
          latestBuild: latestBuild,
          currentVersion: curVer,
          currentBuild: curBuild,
        );
        final forceUpdate = _compareVersions(minV, curVer) > 0;

        return AppUpdateInfo(
          latestVersion: latest,
          latestBuild: latestBuild,
          minVersion: minV,
          releaseNotes: notes,
          playStoreUrl: playUrl,
          iosUrl: iUrl,
          hasUpdate: hasUpdate,
          forceUpdate: forceUpdate,
        );
      }
    } catch (_) {
      // Fail silently if offline or error
    }
    return null;
  }

  static int _compareVersions(String left, String right) {
    try {
      final leftParts = left
          .split('.')
          .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
          .toList();
      final rightParts = right
          .split('.')
          .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
          .toList();
      final maxLen =
          leftParts.length > rightParts.length ? leftParts.length : rightParts.length;
      for (int i = 0; i < maxLen; i++) {
        final l = i < leftParts.length ? leftParts[i] : 0;
        final r = i < rightParts.length ? rightParts[i] : 0;
        if (l > r) return 1;
        if (l < r) return -1;
      }
      return 0;
    } catch (_) {
      return left == right ? 0 : 1;
    }
  }

  static Future<void> openStoreUpdate(AppUpdateInfo info) async {
    final target = AppConfig.isAndroid
        ? (info.playStoreUrl.isNotEmpty ? info.playStoreUrl : AppConfig.playStoreUrl)
        : (info.iosUrl.isNotEmpty ? info.iosUrl : info.playStoreUrl);
    await _launchExternalUrl(target);
  }

  /// Shows the update bottom sheet notification to the user.
  static void showUpdatePrompt(BuildContext context, AppUpdateInfo info) {
    final isAndroid = AppConfig.isAndroid;
    showModalBottomSheet(
      context: context,
      isDismissible: !info.forceUpdate,
      enableDrag: !info.forceUpdate,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: AppColors.primaryLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.system_update_rounded,
                    color: AppColors.primary,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'تحديث جديد متوفر للتطبيق: v${info.latestVersion}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'إصدارك الحالي: v$currentVersion • الإصدار الجديد: v${info.displayVersion}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    info.releaseNotes,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                      height: 1.55,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    openStoreUpdate(info);
                  },
                  icon: Icon(
                    isAndroid ? Icons.shop_rounded : Icons.apple_rounded,
                  ),
                  label: Text(
                    isAndroid ? 'تحديث الآن من Google Play' : 'تحديث التطبيق للآيفون',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                if (!info.forceUpdate) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text(
                      'تذكيري لاحقاً',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  static Future<void> _launchExternalUrl(String url) async {
    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
  }
}
