import 'dart:convert';

import 'package:elrashedy_erp/core/navigation/mobile_router.dart';
import 'package:elrashedy_erp/core/network/api_client.dart';
import 'package:elrashedy_erp/models/nav_item_model.dart';
import 'package:elrashedy_erp/providers/auth_provider.dart';
import 'package:elrashedy_erp/screens/products/jpr_components_screen.dart';
import 'package:elrashedy_erp/screens/settings/jpr_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'server_url': 'http://erp.example.test:8765'});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('MobileRouter resolves jpr_components and jpr_settings', () {
    expect(
      MobileRouter.resolveScreen(
          NavItemModel(title: 'مكونات الأصناف', icon: 'fa-utensils', url: 'jpr_components')),
      isA<JprComponentsScreen>(),
    );
    expect(
      MobileRouter.resolveScreen(
          NavItemModel(title: 'إعدادات فروع JPR', icon: 'fa-sliders', url: 'jpr_settings')),
      isA<JprSettingsScreen>(),
    );
  });

  testWidgets('JprComponentsScreen renders tablet split view, scales quantities, and expands sub-recipes',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = MockClient((req) async {
      if (req.url.path == '/api/v1/catalog/jpr-components/') {
        return _json({
          'count': 2,
          'sections': [
            {'id': 1, 'name': 'عصاير'},
            {'id': 2, 'name': 'الغربي'},
          ],
          'products': [
            {
              'id': 10,
              'name': 'ايس مانجو',
              'image': null,
              'store_id': 1,
              'store_name': 'المصنع',
              'menu_sections': [
                {'id': 1, 'name': 'عصاير'}
              ],
              'patch': 63.0,
              'output_unit': 'كجم',
              'components_count': 2,
              'components': [
                {
                  'id': 101,
                  'product_id': 20,
                  'name': 'بيز ايس',
                  'quantity': 40.0,
                  'unit_name': 'كجم',
                  'secondary_unit_name': null,
                  'secondary_divisor': null,
                  'sub_patch': 75.0,
                  'sub_unit_name': 'كجم',
                  'sub_components': [
                    {
                      'product_id': 30,
                      'name': 'مثبت لبن',
                      'quantity': 11.0,
                      'unit_name': 'كجم',
                      'secondary_unit_name': null,
                      'secondary_divisor': null,
                    }
                  ],
                },
                {
                  'id': 102,
                  'product_id': 21,
                  'name': 'مثبت لبن',
                  'quantity': 14000.0,
                  'unit_name': 'جم',
                  'secondary_unit_name': 'كجم',
                  'secondary_divisor': 1000,
                  'sub_components': [],
                }
              ],
            },
            {
              'id': 11,
              'name': 'تشيز توت',
              'image': null,
              'store_id': 1,
              'store_name': 'الغربي',
              'menu_sections': [
                {'id': 2, 'name': 'الغربي'}
              ],
              'patch': 1.0,
              'output_unit': 'كوب',
              'components_count': 1,
              'components': [
                {
                  'id': 103,
                  'product_id': 22,
                  'name': 'جناش شوكلت',
                  'quantity': 1.0,
                  'unit_name': 'كوب',
                  'sub_components': [],
                }
              ],
            }
          ],
        });
      }
      return _json({});
    });

    final api = ApiClient(client: client);
    final auth = AuthProvider(api);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: JprComponentsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('مكونات الأصناف'), findsOneWidget);
    expect(find.text('ايس مانجو'), findsWidgets);
    expect(find.text('تشيز توت'), findsOneWidget);
    expect(find.text('المقادير لإنتاج 63 كجم'), findsOneWidget);
    expect(find.text('14,000'), findsOneWidget);
    expect(find.text('= 14 كجم'), findsOneWidget);

    // Multiply by 2 -> yield becomes 126, 14,000 becomes 28,000 (= 28 كجم)
    await tester.tap(find.text('×2'));
    await tester.pumpAndSettle();
    expect(find.text('المقادير لإنتاج 126 كجم'), findsOneWidget);
    expect(find.text('28,000'), findsOneWidget);
    expect(find.text('= 28 كجم'), findsOneWidget);

    // Expand sub-recipe
    await tester.tap(find.text('مكوّن مُجهّز · 1 مقادير داخلية'));
    await tester.pumpAndSettle();
    expect(find.textContaining('مكونات «بيز ايس»'), findsOneWidget);

    // Select second product in split view
    await tester.tap(find.text('تشيز توت'));
    await tester.pumpAndSettle();
    expect(find.text('جناش شوكلت'), findsOneWidget);
  });

  testWidgets('JprSettingsScreen toggles branch and posts enabled_branch_ids', (tester) async {
    List<dynamic>? postedIds;
    final client = MockClient((req) async {
      if (req.url.path == '/api/v1/catalog/jpr-settings/' && req.method == 'GET') {
        return _json({
          'enabled_count': 1,
          'total_branches': 2,
          'jpr_products_count': 7,
          'branches': [
            {'id': 1, 'name': 'JPR', 'type': 'SHOP', 'type_display': 'محل', 'show_jpr_components': true},
            {'id': 2, 'name': 'القومية 1', 'type': 'SHOP', 'type_display': 'محل', 'show_jpr_components': false},
          ],
        });
      }
      if (req.url.path == '/api/v1/catalog/jpr-settings/' && req.method == 'POST') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        postedIds = body['enabled_branch_ids'] as List<dynamic>?;
        return _json({
          'enabled_count': 2,
          'total_branches': 2,
          'jpr_products_count': 7,
          'branches': [
            {'id': 1, 'name': 'JPR', 'type': 'SHOP', 'type_display': 'محل', 'show_jpr_components': true},
            {'id': 2, 'name': 'القومية 1', 'type': 'SHOP', 'type_display': 'محل', 'show_jpr_components': true},
          ],
        });
      }
      return _json({});
    });

    final api = ApiClient(client: client);
    final auth = AuthProvider(api);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: JprSettingsScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('JPR'), findsOneWidget);
    expect(find.text('القومية 1'), findsOneWidget);

    await tester.tap(find.text('القومية 1'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('حفظ الإعدادات'));
    await tester.pumpAndSettle();

    expect(postedIds, equals([1, 2]));
    await tester.pump(const Duration(seconds: 4));
  });
}
