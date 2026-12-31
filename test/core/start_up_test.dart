import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:productivity_tracker/core/constants/app_constants.dart';
import 'package:productivity_tracker/core/startup/start_up.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/auth/login_screen.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_organization_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_manager_active_downtimes_provider.dart';
import 'package:productivity_tracker/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the app opens: nothing blank, nothing that waits for a clock, and the
/// first thing drawn is the right screen in the right letters.
void main() {
  Future<ProviderContainer> container(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
        dplOrganizationListProvider.overrideWith((ref) async => const []),
        managerActiveDowntimesProvider.overrideWith((ref) => const Stream.empty()),
        dplApiServiceProvider.overrideWithValue(
          DplApiService(Dio(BaseOptions(baseUrl: 'http://127.0.0.1:1'))),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Widget app(ProviderContainer c) =>
      UncontrolledProviderScope(container: c, child: const ProductionMonitoringApp());

  /// Lets the bundled fonts arrive, so nothing is left running at the end.
  Future<void> settleFonts(WidgetTester tester) async {
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pump();
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('the login page can be used at once, with nothing over it', (tester) async {
    phone(tester);
    final c = await container({});
    await restoreSession(c);
    await tester.pumpWidget(app(c));
    await tester.pump();
    expect(find.text('Sign in to Vistar Pulse').hitTestable(), findsOneWidget);
    // Were anything still covering it, a tap would not reach the button.
    final button = tester.getCenter(find.text('Sign in to Vistar Pulse'));
    final hit = tester.hitTestOnBinding(button);
    final label = tester.renderObject(find.text('Sign in to Vistar Pulse'));
    expect(hit.path.map((e) => e.target), contains(label));
    await settleFonts(tester);
  });

  testWidgets('somebody signed in never sees the login page flash by', (tester) async {
    phone(tester);
    final c = await container({
      AppConstants.tokenKey: 'made-up-token',
      AppConstants.userRoleKey: 'DPL_MANAGER',
      AppConstants.userIdKey: '1',
      AppConstants.usernameKey: 'made-up@example.com',
      AppConstants.userNameKey: 'Made-up Person',
    });
    await restoreSession(c);
    await tester.pumpWidget(app(c));
    for (var i = 0; i < 4; i++) {
      expect(find.byType(LoginScreen), findsNothing, reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await settleFonts(tester);
  });

  group('the first picture', () {
    testWidgets('waits until the letters are there', (tester) async {
      final fonts = Completer<void>();
      tester.binding.deferFirstFrame();
      showWhen(tester.binding, fonts.future);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.sendFramesToEngine, isFalse);
      fonts.complete();
      await tester.pump();
      expect(tester.binding.sendFramesToEngine, isTrue);
    });

    testWidgets('does not wait for ever, nor for a font that fails', (tester) async {
      tester.binding.deferFirstFrame();
      showWhen(tester.binding, Completer<void>().future, limit: const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 4));
      expect(tester.binding.sendFramesToEngine, isTrue);

      tester.binding.deferFirstFrame();
      showWhen(tester.binding, Future<void>.error(StateError('no such font')));
      await tester.pump();
      expect(tester.binding.sendFramesToEngine, isTrue);
    });
  });

  test('every weight on the everyday screens comes with the app', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    for (final w in FontWeight.values.where((w) => w.value >= 400)) {
      GoogleFonts.manrope(fontWeight: w);
    }
    GoogleFonts.bricolageGrotesque(fontWeight: FontWeight.w800);
    await GoogleFonts.pendingFonts(); // throws for one that is not bundled
  });

  test('the web page shows the logo itself, before it loads anything', () {
    final page = File('web/index.html').readAsStringSync();
    final logo = page.indexOf('data:image/webp;base64,');
    expect(logo, greaterThan(0));
    expect(logo, lessThan(page.indexOf('_flutter.loader.load')));
    expect(page, contains('flutter-first-frame')); // and takes it away again
  });
}
