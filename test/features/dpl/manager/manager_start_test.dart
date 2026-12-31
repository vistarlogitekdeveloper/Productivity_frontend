import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_permissions_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/manager_shell.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_manager_active_downtimes_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_period.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_reports_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_viewer_only_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/screens/masters/manpower_master_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the manager's app asks the server for, and when.
///
/// It used to load every tab at once, and Plans and Reports both asked for
/// everything ever made. These tests run the real shell and the real
/// [DplApiService] over a stand-in server that remembers each request.

class _Server implements HttpClientAdapter {
  final List<RequestOptions> seen = [];

  static const _machines = [
    {'id': 1, 'machine_name': 'Press A'},
    {'id': 2, 'machine_name': 'Press B'},
  ];

  static Object _answer(RequestOptions o) => switch (o.path) {
        '/manager/machines' => _machines,
        '/manager/supervisors' => const <Object>[],
        '/manager/shifts' => const [
            {'id': 7, 'code': 'A', 'name': 'Morning shift'},
          ],
        '/manager/plans' => const [
            {
              'id': 11,
              'plan_date': '2026-12-14',
              'machine_id': 1,
              'machine_name': 'Press A',
              'supervisor_name': 'Made-up Person',
              'status': 'draft',
              'total_plan_qty': 100,
              'total_actual_qty': 40,
            },
          ],
        '/manager/reports/plan-vs-actual' => const [
            {'machine_id': 1, 'machine_name': 'Press A', 'plan_qty': 1200, 'actual_qty': 900},
            {'machine_id': 2, 'machine_name': 'Press B', 'plan_qty': 800, 'actual_qty': 100},
          ],
        '/manager/dashboard' => const {'date': '2026-12-15', 'machines': <Object>[]},
        '/manager/reports/dpl-chart' => const {'days': <Object>[], 'rows': <Object>[]},
        _ => const <Object>[],
      };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    seen.add(options);
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': _answer(options)}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  List<RequestOptions> to(String path) => seen.where((r) => r.path == path).toList();

  List<RequestOptions> get planLists => to('/manager/plans');
}

class _NoExtraTools extends DplPermissionsController {
  @override
  DplPermissions build() => DplPermissions.of(const <String>[]);
}

void main() {
  late _Server server;
  late DateTime today;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
    today = DateTime(2026, 12, 15);
  });

  Widget app(Widget home, {bool viewerOnly = false}) {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))..httpClientAdapter = server;
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
        dplApiServiceProvider.overrideWithValue(DplApiService(dio)),
        dplViewerOnlyProvider.overrideWithValue(viewerOnly),
        dplPermissionsProvider.overrideWith(_NoExtraTools.new),
        dplTodayProvider.overrideWithValue(() => today),
        // The red downtime banner asks again every 30 seconds; not what
        // these tests are about.
        managerActiveDowntimesProvider.overrideWith((ref) => const Stream.empty()),
      ],
      child: MaterialApp(home: home),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openShell(WidgetTester tester, {bool viewerOnly = false}) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const DplManagerShell(), viewerOnly: viewerOnly));
    await settle(tester);
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await settle(tester);
  }

  group('opening the app', () {
    testWidgets('loads the dashboard and nothing of the other tabs', (tester) async {
      await openShell(tester);

      expect(server.to('/manager/dashboard'), isNotEmpty);
      expect(server.planLists, isEmpty);
      expect(
        server.seen.map((r) => r.path).where((p) => p.startsWith('/manager/reports/') && !p.endsWith('dpl-chart')),
        isEmpty,
      );
      expect(server.to('/manager/machines'), isEmpty);
    });

    testWidgets('a viewer who only has two tabs gets the dashboard first too', (tester) async {
      await openShell(tester, viewerOnly: true);
      expect(server.planLists, isEmpty);

      await tab(tester, 'Plans');
      expect(server.planLists, hasLength(1));
      expect(find.textContaining('Press A'), findsWidgets);
    });
  });

  group('Plans', () {
    testWidgets('asks once, from the first of the month, with no end', (tester) async {
      await openShell(tester);
      await tab(tester, 'Plans');

      expect(server.planLists, hasLength(1));
      // No end: half of all plans are entered for the next day, and on the
      // last day of a month that next day is in the next one.
      expect(server.planLists.single.queryParameters, {'from': '2026-12-01'});
      expect(find.textContaining('Press A'), findsWidgets);
    });

    testWidgets('last month and all time are one tap away', (tester) async {
      await openShell(tester);
      await tab(tester, 'Plans');

      await tester.tap(find.text('Last month'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, {'from': '2026-11-01', 'to': '2026-11-30'});

      await tester.tap(find.text('All time'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, isEmpty);

      await tester.tap(find.text('This month'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, {'from': '2026-12-01'});
    });

    testWidgets('in January, last month is December of the year before', (tester) async {
      today = DateTime(2027, 1, 1);
      await openShell(tester);
      await tab(tester, 'Plans');
      expect(server.planLists.last.queryParameters, {'from': '2027-01-01'});

      await tester.tap(find.text('Last month'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, {'from': '2026-12-01', 'to': '2026-12-31'});
    });

    testWidgets('coming back keeps the period that was chosen', (tester) async {
      await openShell(tester);
      await tab(tester, 'Plans');
      await tester.tap(find.text('Last month'));
      await settle(tester);

      await tab(tester, 'Dashboard');
      await tab(tester, 'Plans');
      expect(server.planLists.last.queryParameters, {'from': '2026-11-01', 'to': '2026-11-30'});
    });

    testWidgets('the filter opens from the tab and lists the machines', (tester) async {
      await openShell(tester);
      await tab(tester, 'Plans');

      await tester.tap(find.byTooltip('Filter'));
      await settle(tester);
      expect(find.text('Filter Plans'), findsOneWidget);
      // Nothing has loaded the machines before: the sheet has to wait for
      // them itself, not show a spinner for ever.
      expect(find.text('All machines'), findsOneWidget);

      await tester.tap(find.text('All machines'));
      await settle(tester);
      await tester.tap(find.text('Press B').last);
      await settle(tester);
      await tester.tap(find.text('Apply'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, {'from': '2026-12-01', 'machine_id': 2});
    });

    testWidgets('Clear in the filter goes back to this month, not to everything', (tester) async {
      await openShell(tester);
      await tab(tester, 'Plans');
      await tester.tap(find.text('Last month'));
      await settle(tester);

      await tester.tap(find.byTooltip('Filter'));
      await settle(tester);
      await tester.tap(find.text('Clear'));
      await settle(tester);
      expect(server.planLists.last.queryParameters, {'from': '2026-12-01'});
    });
  });

  group('Reports', () {
    testWidgets('asks once for this month, added up per machine by the server', (tester) async {
      await openShell(tester);
      await tab(tester, 'Reports');

      final asked = server.to('/manager/reports/plan-vs-actual');
      expect(asked, hasLength(1));
      expect(asked.single.queryParameters, {
        'from': '2026-12-01',
        'to': '2026-12-15',
        'group_by': 'machine',
      });
      expect(find.text('01 – 15 Dec'), findsOneWidget);
    });

    testWidgets('writes the period short enough for a phone', (tester) async {
      today = DateTime(2027, 1, 1);
      await openShell(tester);
      await tab(tester, 'Reports');
      expect(find.text('01 Jan'), findsOneWidget);

      await tester.tap(find.text('7D'));
      await settle(tester);
      expect(find.text('26 Dec – 01 Jan'), findsOneWidget);
    });

    testWidgets('shows the totals the server sent', (tester) async {
      await openShell(tester);
      await tab(tester, 'Reports');

      expect(find.text('2,000'), findsOneWidget); // plan, both machines
      expect(find.text('1,000'), findsOneWidget); // actual, both machines
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Press A'), findsWidgets);
      expect(find.text('1,200'), findsOneWidget);
    });

    testWidgets('all time is still there', (tester) async {
      await openShell(tester);
      await tab(tester, 'Reports');

      await tester.tap(find.byTooltip('Clear range'));
      await settle(tester);
      expect(find.text('All time'), findsOneWidget);
      expect(
        server.to('/manager/reports/plan-vs-actual').last.queryParameters,
        {'group_by': 'machine'},
      );
    });

    testWidgets('left open overnight, it moves on to the new day', (tester) async {
      await openShell(tester);
      await tab(tester, 'Reports');

      today = DateTime(2026, 12, 16);
      await tab(tester, 'Dashboard');
      await tab(tester, 'Reports');
      expect(
        server.to('/manager/reports/plan-vs-actual').last.queryParameters['to'],
        '2026-12-16',
      );
    });

    testWidgets('picking both dates keeps both', (tester) async {
      await openShell(tester);
      await tab(tester, 'Reports');

      await tester.tap(find.byIcon(Icons.date_range));
      await settle(tester);
      await tester.tap(find.text('5'));
      await tester.tap(find.text('OK'));
      await settle(tester);
      await tester.tap(find.text('9'));
      await tester.tap(find.text('OK'));
      await settle(tester);

      final last = server.to('/manager/reports/plan-vs-actual').last.queryParameters;
      expect(last['from'], '2026-12-05');
      expect(last['to'], '2026-12-09');
    });
  });

  group('the period of Reports', () {
    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [dplTodayProvider.overrideWithValue(() => today)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('a period somebody picked does not move with the day', () {
      final c = container();
      final ctrl = c.read(dplReportRangeProvider.notifier);
      ctrl.set(DplReportRange(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 15)));
      today = DateTime(2026, 12, 16);
      ctrl.moveToToday();
      expect(c.read(dplReportRangeProvider).to, DateTime(2026, 12, 15));
    });

    test('a new month starts at its own first day and keeps the machine', () {
      final c = container();
      final ctrl = c.read(dplReportRangeProvider.notifier);
      ctrl.set(c.read(dplReportRangeProvider).copyWith(machineId: 2));
      today = DateTime(2027, 1, 1);
      ctrl.moveToToday();
      final r = c.read(dplReportRangeProvider);
      expect((r.from, r.to, r.machineId), (DateTime(2027, 1, 1), DateTime(2027, 1, 1), 2));
    });
  });

  testWidgets('the Manpower filter lists machines and shifts nobody loaded before', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const DplManpowerMasterScreen()));
    await settle(tester);

    await tester.tap(find.byTooltip('Filter'));
    await settle(tester);
    expect(find.text('Filter Manpower'), findsOneWidget);
    expect(find.text('All shifts'), findsOneWidget);
    expect(find.text('All machines (incl. shift-wide)'), findsOneWidget);
  });
}
