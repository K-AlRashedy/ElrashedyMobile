import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:elrashedy_erp/core/network/api_client.dart';
import 'package:elrashedy_erp/core/services/app_update_service.dart';

void main() {
  group('AppUpdateService', () {
    test('isNewerRelease compares semantic versions and build numbers', () {
      expect(
        AppUpdateService.isNewerRelease(
          latestVersion: '1.7.0',
          latestBuild: 2050,
          currentVersion: '1.6.0',
          currentBuild: 2050,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isNewerRelease(
          latestVersion: '1.6.0',
          latestBuild: 2060,
          currentVersion: '1.6.0',
          currentBuild: 2050,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isNewerRelease(
          latestVersion: '1.6.0',
          latestBuild: 2050,
          currentVersion: '1.6.0',
          currentBuild: 2050,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isNewerRelease(
          latestVersion: '1.5.0',
          latestBuild: 2099,
          currentVersion: '1.6.0',
          currentBuild: 2050,
        ),
        isFalse,
      );
    });

    test('checkForUpdate detects update and parses Play Store metadata', () async {
      final api = ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/api/v1/app/version/');
          return http.Response(
            jsonEncode({
              'ok': true,
              'latest_version': '1.7.0',
              'latest_build': 2065,
              'min_version': '1.0.0',
              'release_notes': 'تحديث جديد متاح على متجر بلاي.',
              'play_store_url':
                  'https://play.google.com/store/apps/details?id=com.elrashedy.elrashedyos',
              'ios_url': 'https://example.test/ios.ipa',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      )..setBaseUrl('https://example.test');

      final info = await AppUpdateService.checkForUpdate(
        api,
        installedVersion: '1.6.0',
        installedBuild: 2050,
      );

      expect(info, isNotNull);
      expect(info!.hasUpdate, isTrue);
      expect(info.forceUpdate, isFalse);
      expect(info.latestVersion, '1.7.0');
      expect(info.latestBuild, 2065);
      expect(
        info.playStoreUrl,
        'https://play.google.com/store/apps/details?id=com.elrashedy.elrashedyos',
      );
    });
  });
}
