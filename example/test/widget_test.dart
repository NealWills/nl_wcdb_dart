import 'package:flutter_test/flutter_test.dart';

import 'package:nl_wcdb_example/main.dart';

void main() {
  testWidgets('example app renders action buttons', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('nl_wcdb example'), findsOneWidget);
    expect(find.text('Open encrypted'), findsOneWidget);
    expect(find.text('Tx rollback'), findsOneWidget);
  });
}
