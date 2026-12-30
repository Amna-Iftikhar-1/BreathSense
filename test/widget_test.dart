// Basic smoke test for the BreathSense app.
// Firebase is not initialized in test environment, so this only verifies
// the widget tree structure, not runtime Firebase behaviour.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:breathsense/providers/auth_provider.dart';
import 'package:breathsense/screens/splash_screen.dart';

void main() {
  testWidgets('SplashScreen renders BreathSense title',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
        ],
        child: const MaterialApp(home: SplashScreen()),
      ),
    );

    expect(find.text('BreathSense'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
