import 'package:elrashedy_erp/widgets/searchable_option_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Searches Arabic options and selects the matching value', (tester) async {
    int? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, update) => SearchableOptionField<int>(
        label: 'حساب المصروف', value: selected,
        options: const {1: 'نقل الموظفين', 2: 'إيجار المكتب'},
        onChanged: (value) => update(() => selected = value),
      ),
    ))));
    await tester.tap(find.text('ابحث واختر'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ايجار');
    await tester.pumpAndSettle();
    expect(find.text('نقل الموظفين'), findsNothing);
    await tester.tap(find.text('إيجار المكتب'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(find.text('إيجار المكتب'), findsOneWidget);
  });
}
