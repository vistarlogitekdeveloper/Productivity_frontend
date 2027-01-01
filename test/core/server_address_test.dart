import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/core/constants/app_constants.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_organization_provider.dart';
import 'package:productivity_tracker/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which server a build talks to, and that a test build says so. Run it both
/// ways:
///
///     flutter test test/core/server_address_test.dart
///     flutter test --dart-define=API_BASE_URL=https://test.example.com \
///       test/core/server_address_test.dart
void main() {
  const named = String.fromEnvironment('API_BASE_URL');

  test('the live website is built without an address, and uses production', () {
    expect(
      AppConstants.dplApiBaseUrl,
      named.isEmpty
          ? 'https://api.vistarlogitek.com/api/v1/dpl'
          : '$named/api/v1/dpl',
    );
    expect(AppConstants.isProduction, named.isEmpty);
  });

  testWidgets('only a build for another server carries the TEST ribbon', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
          dplOrganizationListProvider.overrideWith((ref) async => const []),
        ],
        child: const ProductionMonitoringApp(),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final ribbon = find.byWidgetPredicate((w) => w is Banner && w.message == 'TEST');
    expect(ribbon, named.isEmpty ? findsNothing : findsOneWidget);
  });
}
