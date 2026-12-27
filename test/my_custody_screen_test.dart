import 'dart:convert';

import 'package:elrashedy_erp/core/network/api_client.dart';
import 'package:elrashedy_erp/screens/safe/my_custody_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Custody shows available balance and pending expenses separately', (tester) async {
    final api = ApiClient(client: MockClient((request) async {
      expect(request.url.path, endsWith('/treasury/my-custody/'));
      return http.Response(jsonEncode({
        'balance': '1000.00',
        'pending_total': '150.00',
        'available_balance': '850.00',
        'can_submit': true,
        'claims': [],
        'statement': [],
      }), 200, headers: {'content-type': 'application/json'});
    }));
    await tester.pumpWidget(MaterialApp(home: MyCustodyScreen(api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('850.00'), findsOneWidget);
    expect(find.textContaining('150.00'), findsOneWidget);
    expect(find.text('تسجيل مصروف'), findsOneWidget);
    api.close();
  });
}
