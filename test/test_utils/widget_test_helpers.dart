import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pumps a widget inside a minimal [MaterialApp] shell to ensure
/// theming, localization and navigator infrastructure are available.
Future<void> pumpMaterialShell(
  WidgetTester tester, {
  required Widget child,
  ThemeData? theme,
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
  bool withScaffold = true,
}) async {
  final ThemeData materialTheme = theme ?? ThemeData(useMaterial3: true);
  final Widget app = MaterialApp(
    theme: materialTheme,
    home: withScaffold ? Scaffold(body: child) : child,
    navigatorObservers: observers,
  );
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

/// Convenience wrapper that returns a [MaterialApp] for cases where
/// tests need additional configuration beyond [pumpMaterialShell].
Widget buildTestApp(
  Widget child, {
  ThemeData? theme,
  List<NavigatorObserver> observers = const <NavigatorObserver>[],
  bool withScaffold = true,
}) {
  final ThemeData materialTheme = theme ?? ThemeData(useMaterial3: true);
  return MaterialApp(
    theme: materialTheme,
    home: withScaffold ? Scaffold(body: child) : child,
    navigatorObservers: observers,
  );
}
