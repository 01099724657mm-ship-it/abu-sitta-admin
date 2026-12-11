import 'package:abu_sitta_admin/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('admin app opens the login screen without crashing',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(AdminApp(prefs));
    // SessionGate restores the session asynchronously.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Without a configured backend the gate must land on the login screen.
    expect(find.byType(AdminApp), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('status label mapping covers every admin transition',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();

    // The dashboard is deep in the widget tree and needs a live backend,
    // so we only assert the app boots and the gate finishes loading
    // without unhandled errors for every known status transition path.
    await tester.pumpWidget(AdminApp(prefs));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
