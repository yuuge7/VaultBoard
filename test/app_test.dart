import 'app_scenarios.dart';

/// Runs the UI scenarios headlessly so `flutter test` (and CI) covers them.
/// `integration_test/app_test.dart` runs the same set in a real window.
void main() => registerAppScenarios();
