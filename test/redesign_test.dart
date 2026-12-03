import 'dart:convert';

import 'package:elrashedy_erp/core/network/api_client.dart';
import 'package:elrashedy_erp/main.dart';
import 'package:elrashedy_erp/providers/auth_provider.dart';
import 'package:elrashedy_erp/widgets/numeric_keypad_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response jsonResponse(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200,
        headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'server_url': 'http://erp.example.test:8765'});
    FlutterSecureStorage.setMockInitialValues({});
  });

  Future<AuthProvider> openApp(
    WidgetTester tester,
    Size size,
    Future<http.Response> Function(http.Request) respond,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final api = ApiClient(client: MockClient(respond));
    final auth = AuthProvider(api);
    api.onUnauthorized = auth.expireSession;
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: api),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: const ElrashedyErpApp(),
      ),
    );
    await tester.pumpAndSettle();
    return auth;
  }

  testWidgets('Saved custom server remains hidden until the menu opens',
      (tester) async {
    await openApp(tester, const Size(360, 720), (_) async => jsonResponse({}));
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('عنوان السيرفر'), findsNothing);
    expect(find.text('http://erp.example.test:8765'), findsNothing);

    await tester.tap(find.byTooltip('خيارات تسجيل الدخول'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إعدادات السيرفر'));
    await tester.pumpAndSettle();

    expect(find.text('عنوان السيرفر'), findsOneWidget);
    expect(find.text('http://erp.example.test:8765'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(find.text('عنوان السيرفر'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Order search keeps its input when the keyboard resizes the screen',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    final searches = <String?>[];
    var requestedRecommendations = false;
    await openApp(tester, const Size(360, 760), (request) async {
      if (request.url.path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {
            'id': 2,
            'username': 'مستخدم الطلبات',
            'permissions': ['factory.add_orders'],
          },
          'nav': [
            {
              'id': 'orders',
              'title': 'الطلبات',
              'items': [
                {'title': 'إنشاء طلب', 'url': 'addorder', 'quick': true},
                {'title': 'سجل الطلبات', 'url': 'orders', 'quick': true},
                {'title': 'جدول الأصناف', 'url': 'products', 'quick': true},
              ],
            },
          ],
        });
      }
      if (request.url.path == '/api/v1/orders/top-products/') {
        requestedRecommendations = true;
      }
      if (request.url.path == '/api/v1/orders/catalog/') {
        searches.add(request.url.queryParameters['q']);
        return jsonResponse({
          'results': [
            {'id': 3, 'name': 'QA Sugar', 'unit': 'كيلو'},
          ],
        });
      }
      return jsonResponse({'products': []});
    });

    expect(find.text('جدول الأصناف'), findsNothing);
    expect(find.text('سجل الطلبات'), findsNothing);
    await tester.tap(find.text('إنشاء طلب'));
    await tester.pumpAndSettle();
    expect(searches, isEmpty);
    expect(requestedRecommendations, isFalse);
    expect(find.byTooltip('تصفح الأصناف'), findsNothing);
    expect(find.text('تصفح كتالوج الأصناف الكامل'), findsNothing);
    final search = find.byType(EditableText);
    await tester.showKeyboard(search);
    final input = tester.state<EditableTextState>(search);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.state<EditableTextState>(search), same(input));

    await tester.enterText(search, 'QA');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('QA Sugar'), findsOneWidget);
    expect(searches, ['QA']);

    await tester.tap(find.text('QA Sugar'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('عرض الطلب (1)'));
    await tester.pumpAndSettle();
    final note = find.byType(EditableText).at(1);
    await tester.showKeyboard(note);
    final noteInput = tester.state<EditableTextState>(note);
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(tester.state<EditableTextState>(note), same(noteInput));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shift entry submits without requesting shift history',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    final shiftRequests = <String>[];
    await openApp(tester, const Size(360, 760), (request) async {
      final path = request.url.path;
      if (path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {
            'id': 5,
            'username': 'كاشير',
            'permissions': ['factory.add_cashin'],
          },
          'nav': [
            {
              'id': 'safe',
              'title': 'الخزينة',
              'items': [
                {'title': 'إضافة أمر توريد', 'url': 'add_cashin', 'quick': true},
                {'title': 'الورديات المعلقة', 'url': 'safe_pending_transactions', 'quick': true},
              ],
            },
          ],
        });
      }
      if (path == '/api/v1/treasury/options/') {
        return jsonResponse({
          'branches': [{'id': 4, 'name': 'القاهرة'}],
          'operational_date': '2026-12-02',
        });
      }
      if (path.startsWith('/api/v1/treasury/shifts/')) {
        shiftRequests.add('${request.method} $path');
      }
      return jsonResponse({'id': 3});
    });

    expect(find.text('الورديات المعلقة'), findsNothing);
    await tester.tap(find.text('إضافة أمر توريد'));
    await tester.pumpAndSettle();
    final submit = find.text('إرسال أمر التوريد');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('تم تسجيل توريد الوردية بنجاح'), findsOneWidget);
    expect(find.text('الورديات'), findsNothing);
    expect(shiftRequests, ['POST /api/v1/treasury/shifts/create/']);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  for (final (device, size) in const [
    ('phone', Size(360, 760)),
    ('landscape phone', Size(760, 360)),
    ('tablet', Size(960, 800)),
  ]) {
    testWidgets('$device shows only the permitted ERP destinations and tabs',
        (tester) async {
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
      var stockPermission = true;
      var requestedStock = false;
      final auth = await openApp(tester, size, (request) async {
        if (request.url.path == '/api/v1/bootstrap/') {
          return jsonResponse({
            'user': {
              'id': 2,
              'username': 'مخزن القاهرة',
              'branch_name': 'القاهرة'
            },
            'nav': [
              if (stockPermission)
                {
                  'id': 'inventory',
                  'title': 'المخازن والإنتاج',
                  'items': [
                    {
                      'title': 'جرد المخزون العام',
                      'url': 'branchstocks',
                      'quick': true
                    },
                    {'title': 'التقارير اليومية', 'url': 'daily_Report'},
                  ],
                },
            ],
          });
        }
        if (request.url.path == '/api/v1/stock/') requestedStock = true;
        expect(request.url.path, isNot('/api/v1/catalog/products/'));
        return jsonResponse({'results': []});
      });

      expect(find.byType(NavigationBar),
          device == 'tablet' ? findsNothing : findsOneWidget);
      expect(find.text('التقارير'), findsNothing);
      expect(find.text('إعدادات النظام'), findsNothing);
      expect(find.text('جرد المخزون العام'), findsOneWidget);

      await tester.tap(find.text('جرد المخزون العام'));
      await tester.pumpAndSettle();
      expect(requestedStock, isTrue);
      expect(find.text('أرصدة المخزون'), findsOneWidget);
      expect(find.text('الحركة اليومية'), findsOneWidget);
      expect(find.text('الجرد الفعلي'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);

      stockPermission = false;
      await tester.runAsync(auth.refreshSession);
      await tester.pumpAndSettle();
      expect(find.text('أرصدة المخزون'), findsNothing);
      expect(find.text('جرد المخزون العام'), findsNothing);
      expect(find.text('لا توجد أقسام متاحة لحسابك.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Product viewers can export without seeing batch update controls',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    await openApp(tester, const Size(360, 760), (request) async {
      if (request.url.path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {'id': 4, 'username': 'مستخدم الأصناف'},
          'nav': [
            {
              'id': 'catalog',
              'title': 'محتويات النظام',
              'items': [
                {'title': 'جدول الأصناف', 'url': 'products', 'quick': true},
              ],
            },
          ],
        });
      }
      if (request.url.path == '/api/v1/catalog/products/export/') {
        return jsonResponse({
          'results': [
            {'id': 5, 'name': 'QA Sugar', 'type': 'RM'},
          ],
        });
      }
      if (request.url.path == '/api/v1/catalog/products/') {
        return jsonResponse({'results': [{'id': 5, 'name': 'QA Sugar'}]});
      }
      if (request.url.path == '/api/v1/catalog/products/5/') {
        return jsonResponse({'id': 5, 'name': 'QA Sugar', 'components': []});
      }
      return jsonResponse({'results': []});
    });

    await tester.tap(find.text('جدول الأصناف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('QA Sugar'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('تعديل الصنف'), findsNothing);
    expect(find.text('أرشفة الصنف'), findsNothing);
    expect(find.text('إضافة مكوّن'), findsNothing);
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('تصدير الأصناف'));
    await tester.pumpAndSettle();
    expect(find.text('نسخ CSV للحافظة'), findsOneWidget);
    expect(find.text('حفظ التعديلات'), findsNothing);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('QA Sugar')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tablet product entry loads only the permitted form options',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    final productRequests = <String>[];
    await openApp(tester, const Size(960, 800), (request) async {
      if (request.url.path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {
            'id': 7,
            'username': 'مستخدم إدخال الأصناف',
            'permissions': ['factory.add_products'],
          },
          'nav': [
            {
              'id': 'content',
              'title': 'محتويات النظام',
              'items': [
                {'title': 'إنشاء صنف جديد', 'url': 'addproduct', 'quick': true},
                {'title': 'جدول الأصناف', 'url': 'products', 'quick': true},
              ],
            },
          ],
        });
      }
      if (request.url.path.startsWith('/api/v1/catalog/products/')) {
        productRequests.add(request.url.path);
      }
      return jsonResponse({
        'units': [{'id': 2, 'name': 'كيلو'}],
        'stores': [{'id': 3, 'name': 'المخزن الرئيسي'}],
        'menu_sections': [],
      });
    });

    expect(find.text('جدول الأصناف'), findsNothing);
    await tester.tap(find.text('إنشاء صنف جديد').first);
    await tester.pumpAndSettle();
    expect(find.text('إضافة صنف جديد'), findsOneWidget);
    expect(find.text('كيلو'), findsOneWidget);
    expect(find.text('صنف محوّل/تابع'), findsNothing);
    expect(productRequests, ['/api/v1/catalog/products/options/']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Shift entry supports employee advances, supplier payments, and 2-level expenses',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    Map<String, dynamic>? submittedPayload;

    await openApp(tester, const Size(420, 860), (request) async {
      final path = request.url.path;
      if (path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {
            'id': 5,
            'username': 'كاشير',
            'permissions': ['factory.add_cashin'],
          },
          'nav': [
            {
              'id': 'safe',
              'title': 'الخزينة',
              'items': [
                {'title': 'إضافة أمر توريد', 'url': 'add_cashin', 'quick': true},
              ],
            },
          ],
        });
      }
      if (path == '/api/v1/treasury/options/') {
        return jsonResponse({
          'branches': [
            {'id': 4, 'name': 'القاهرة'}
          ],
          'all_branches': [
            {'id': 4, 'name': 'القاهرة'},
            {'id': 9, 'name': 'المصنع'}
          ],
          'shifts': [
            {'value': 'day', 'label': 'صباحية'}
          ],
          'accounts': [
            {'id': 10, 'name': 'مصاريف تشغيل', 'parent_id': null, 'is_general': false},
            {'id': 11, 'name': 'كهرباء', 'parent_id': 10, 'is_general': false},
          ],
          'suppliers': [
            {'id': 21, 'name': 'مورد الألبان'},
          ],
          'employees': [
            {'id': 31, 'name': 'أحمد علي', 'job_title': 'كاشير', 'branch_id': 4, 'branch_name': 'القاهرة'},
            {'id': 32, 'name': 'محمود حسن', 'job_title': 'سائق', 'branch_id': 9, 'branch_name': 'المصنع'},
          ],
          'operational_date': '2026-12-03',
        });
      }
      if (path == '/api/v1/treasury/shifts/create/') {
        submittedPayload = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse({'id': 101});
      }
      return jsonResponse({});
    });

    await tester.tap(find.text('إضافة أمر توريد'));
    await tester.pumpAndSettle();

    // 1. Add employee advance with searchable picker
    final addAdvBtn = find.text('إضافة سلفة');
    await tester.ensureVisible(addAdvBtn);
    await tester.tap(addAdvBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.text('أحمد علي — كاشير — القاهرة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'احمد');
    await tester.pumpAndSettle();
    await tester.tap(find.text('أحمد علي'));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(AppNumericField)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+100'));
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'ملاحظات السلفة'), 'سلفة يومية');
    await tester.tap(find.text('إضافة').last);
    await tester.pumpAndSettle();
    expect(find.text('أحمد علي — 100 ج.م'), findsOneWidget);

    // 2. Add supplier payment
    final addSupBtn = find.text('إضافة سداد');
    await tester.ensureVisible(addSupBtn);
    await tester.tap(addSupBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(AppNumericField)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+200'));
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'ملاحظات / رقم الإيصال'), 'إيصال 5');
    await tester.tap(find.text('إضافة').last);
    await tester.pumpAndSettle();
    expect(find.text('مورد الألبان — 200 ج.م'), findsOneWidget);

    // 3. Add 2-level expense with beneficiary branch
    final addExpBtn = find.text('إضافة مصروف');
    await tester.ensureVisible(addExpBtn);
    await tester.tap(addExpBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.text('القاهرة').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('المصنع'));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(AppNumericField)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+50'));
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'البيان'), 'فاتورة');
    await tester.tap(find.text('إضافة').last);
    await tester.pumpAndSettle();
    expect(find.text('كهرباء — 50 ج.م'), findsOneWidget);

    // Live total = 100 + 200 + 50 = 350.00
    expect(find.text('350.00 ج.م'), findsOneWidget);

    final submit = find.text('إرسال أمر التوريد');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(submittedPayload, isNotNull);
    expect(submittedPayload!['real_amount'], '350.00');
    expect((submittedPayload!['employee_advances'] as List).single['employee_id'], 31);
    expect((submittedPayload!['employee_advances'] as List).single['amount'], '100');
    expect((submittedPayload!['supplier_payments'] as List).single['supplier_id'], 21);
    expect((submittedPayload!['supplier_payments'] as List).single['amount'], '200');
    expect((submittedPayload!['expenses'] as List).single['account_id'], 11);
    expect((submittedPayload!['expenses'] as List).single['beneficiary_branch_id'], 9);
    expect((submittedPayload!['expenses'] as List).single['amount'], '50');
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('Advances, Expenses, and Suppliers screens support Arabic search, date chips, and totals',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'test-session'});
    final apiCalls = <String>[];

    await openApp(tester, const Size(420, 860), (request) async {
      final path = request.url.path;
      apiCalls.add('${request.url.path}?${request.url.query}');
      if (path == '/api/v1/bootstrap/') {
        return jsonResponse({
          'user': {
            'id': 8,
            'username': 'مدير مالي',
            'permissions': [
              'factory.add_direct_advance',
              'factory.view_expenses',
              'factory.view_suppliers',
              'factory.view_operations',
            ],
          },
          'nav': [
            {
              'id': 'finance',
              'title': 'الخزينة والمصروفات',
              'items': [
                {'title': 'سلف الموظفين', 'url': 'direct_advances', 'quick': true},
                {'title': 'سجل المصروفات', 'url': 'expenses', 'quick': true},
                {'title': 'دفعات الموردين', 'url': 'supplier_receipts', 'quick': true},
              ],
            },
          ],
        });
      }
      if (path == '/api/v1/treasury/options/') {
        return jsonResponse({
          'branches': [{'id': 4, 'name': 'القاهرة'}],
          'employees': [{'id': 31, 'name': 'أحمد علي', 'branch_name': 'القاهرة'}],
        });
      }
      if (path == '/api/v1/treasury/advances/') {
        return jsonResponse({
          'results': [
            {
              'id': 1,
              'employee': {'id': 31, 'name': 'أحمد علي', 'branch_name': 'القاهرة'},
              'amount': '150.00',
              'date': '2026-12-03',
              'notes': 'سلفة اليوم',
              'cash_in_id': null,
              'source_branch_name': 'خزينة الشركة',
              'is_approved': true,
            }
          ],
          'count': 1,
          'summary': {'total_amount': '150.00', 'count': 1},
        });
      }
      if (path == '/api/v1/expenses/options/') {
        return jsonResponse({
          'results': [{'id': 11, 'name': 'كهرباء', 'parent_name': 'مصاريف تشغيل'}],
          'has_next': false,
        });
      }
      if (path == '/api/v1/expenses/') {
        return jsonResponse({
          'results': [
            {
              'id': 5,
              'account': {'id': 11, 'name': 'كهرباء', 'parent_name': 'مصاريف تشغيل'},
              'beneficiary_branch': {'id': 4, 'name': 'القاهرة'},
              'amount': '85.00',
              'reason': 'فاتورة كهرباء',
              'date': '2026-12-03',
              'is_canceled': false,
              'is_standalone': true,
            }
          ],
          'count': 1,
          'summary': {'total_amount': '85.00', 'count': 1},
        });
      }
      if (path == '/api/v1/purchases/receipts/') {
        return jsonResponse({
          'results': [
            {
              'id': 9,
              'supplier': {'id': 21, 'name': 'مورد الألبان'},
              'payment_method': 'كاش',
              'bills_count': 1,
              'amount': '400.00',
              'notes': 'سداد نقدي',
            }
          ],
          'count': 1,
          'summary': {'total_amount': '400.00', 'count': 1},
        });
      }
      return jsonResponse({'results': []});
    });

    // 1. Direct Advances tab: quick-date chip + totals + Arabic search
    await tester.tap(find.text('سلف الموظفين').first);
    await tester.pumpAndSettle();
    expect(find.text('النتائج: 1 سلفة'), findsOneWidget);
    expect(find.text('الإجمالي: 150.00 ج.م'), findsOneWidget);
    await tester.tap(find.text('سلف اليوم'));
    await tester.pumpAndSettle();
    expect(apiCalls.any((c) => c.startsWith('/api/v1/treasury/advances/?') && c.contains('start_date=')), isTrue);
    await tester.enterText(find.widgetWithText(TextField, 'ابحث باسم الموظف أو الملاحظات أو الفرع...'), 'احمد');
    await tester.pumpAndSettle();
    expect(find.text('أحمد علي'), findsOneWidget);
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();

    // 2. Expenses screen: presets + totals + search
    await tester.tap(find.text('سجل المصروفات').first);
    await tester.pumpAndSettle();
    expect(find.text('النتائج: 1 مصروف'), findsOneWidget);
    expect(find.text('الإجمالي: 85.00 ج.م'), findsOneWidget);
    await tester.tap(find.text('مصاريف اليوم'));
    await tester.pumpAndSettle();
    expect(apiCalls.any((c) => c.startsWith('/api/v1/expenses/?') && c.contains('start_date=')), isTrue);
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
    await tester.pumpAndSettle();

    // 3. Suppliers receipts tab: search + totals + date chip
    await tester.tap(find.text('دفعات الموردين').first);
    await tester.pumpAndSettle();
    expect(find.text('السندات: 1'), findsOneWidget);
    expect(find.text('الإجمالي: 400.00 ج.م'), findsOneWidget);
    await tester.tap(find.text('اليوم'));
    await tester.pumpAndSettle();
    expect(apiCalls.any((c) => c.startsWith('/api/v1/purchases/receipts/?') && c.contains('start_date=')), isTrue);
    expect(tester.takeException(), isNull);
  });
}
