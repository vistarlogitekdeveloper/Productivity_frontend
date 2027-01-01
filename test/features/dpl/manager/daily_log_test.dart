import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_permissions_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_daily_log_report_provider.dart';
import 'package:productivity_tracker/features/dpl/manager/providers/dpl_period.dart';
import 'package:productivity_tracker/features/dpl/manager/screens/reports_screen.dart';
import 'package:productivity_tracker/features/dpl/manager/services/dpl_daily_log_exporter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Daily Log, its Excel and its PDF hold every plan of the chosen range
/// with its parts, or say plainly what is missing.
///
/// Real provider, screen and exporters over a stand-in server.

class _Server implements HttpClientAdapter {
  _Server(this.count);

  /// Plans in the range; plan 1 is the oldest, five plans a day.
  final int count;

  /// A server of before the address that gives plans with their parts.
  bool old = false;

  /// From this portion on (1 is the first) the server fails.
  int? failsFromPortion;

  /// Plans whose details cannot be read (old server).
  Set<int> brokenDetails = {};

  Future<void>? hold;

  final List<RequestOptions> seen = [];

  List<RequestOptions> to(String path) => seen.where((r) => r.path == path).toList();
  int get details => seen.where((r) => RegExp(r'^/manager/plans/\d+$').hasMatch(r.path)).length;

  static Map<String, Object?> _header(int id) => {
        'id': id,
        'plan_date': '2026-12-${((id - 1) ~/ 5 + 1).toString().padLeft(2, '0')}',
        'machine_id': id % 3,
        'machine': {'id': id % 3, 'machine_name': 'Line ${id % 3}'},
        'supervisor': {'id': 9, 'name': 'Made-up Person'},
        'status': 'completed',
        'total_plan_qty': [for (final i in _items(id)) i['plan_qty'] as int].fold<int>(0, (a, b) => a + b),
        'total_actual_qty': [for (final i in _items(id)) i['actual_qty'] as int].fold<int>(0, (a, b) => a + b),
        'remarks': id % 4 == 0 ? 'plan remark $id' : null,
      };

  /// Up to three parts; every tenth plan has none.
  static List<Map<String, Object?>> _items(int id) => [
        for (var n = 1; n <= (id % 10 == 0 ? 0 : id % 3 + 1); n++)
          {
            'id': id * 10 + n,
            'plan_no': n,
            'part_id': n,
            'part': {'id': n, 'customer_part_no': 'PN-$id-$n', 'description': 'Part $n'},
            'plan_qty': 100 + id,
            'actual_qty': 90 + n,
            'sequence': n,
            'status': 'completed',
            'shift_code': 'A',
            'start_time': '2026-12-01T04:00:00.000Z',
            'end_time': '2026-12-01T06:${(id % 60).toString().padLeft(2, '0')}:00.000Z',
            'downtime_minutes': n * 5,
            'total_paused_minutes': n * 7,
          },
      ];

  static Map<String, Object?> _full(int id) => {..._header(id), 'items': _items(id)};

  (int, Object) _answer(RequestOptions o) {
    (int, Object) ok(Object data) => (200, {'success': true, 'data': data});
    (int, Object) no(int status, String code) => (status, {'success': false, 'error': code, 'code': code});
    if (o.path == '/manager/plans') {
      return ok({
        'plans': [for (var id = count; id >= 1; id--) _header(id)],
      });
    }
    if (o.path == '/manager/plans-with-items') {
      if (old) return (404, 'Cannot GET /manager/plans-with-items');
      if (failsFromPortion case final n? when to(o.path).length >= n) return no(500, 'BOOM');
      final after = (o.queryParameters['after_id'] as int?) ?? 0;
      final ids = [for (var id = after + 1; id <= count && id <= after + 100; id++) id];
      return ok({
        'plans': [for (final id in ids) _full(id)],
        'next_after_id': ids.isNotEmpty && ids.last < count ? ids.last : null,
      });
    }
    if (RegExp(r'^/manager/plans/(\d+)$').firstMatch(o.path) case final m?) {
      final id = int.parse(m.group(1)!);
      return brokenDetails.contains(id) ? no(500, 'BOOM') : ok({'plan': _full(id)});
    }
    return ok(const <Object>[]);
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options);
    if (options.path.startsWith('/manager/plans')) await hold;
    final (status, body) = _answer(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoExtraTools extends DplPermissionsController {
  @override
  DplPermissions build() => DplPermissions.of(const <String>[]);
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  // One ProviderScope type for the provider tests and the screen tests.
  dynamic overrides(_Server server) => [
        sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
        dplApiServiceProvider.overrideWithValue(
          DplApiService(Dio(BaseOptions(baseUrl: 'https://example.invalid'))..httpClientAdapter = server),
        ),
        dplPermissionsProvider.overrideWith(_NoExtraTools.new),
        dplTodayProvider.overrideWithValue(() => DateTime(2026, 12, 31)),
      ];

  Future<DplDailyLogReport> load(_Server server) async {
    final c = ProviderContainer(overrides: overrides(server));
    addTearDown(c.dispose);
    final sub = c.listen(dplDailyLogReportProvider, (_, _) {});
    addTearDown(sub.close);
    final res = await c.read(dplDailyLogReportProvider.future);
    expect(res.isOk, isTrue);
    return res.data!;
  }

  String line(DplDailyLogRow r) => [
        r.planDate, r.planId, r.machineName, r.supervisorName, r.itemId, r.planNo, r.partLabel, r.shiftLabel,
        r.status, r.planQty, r.actualQty, r.startTime, r.endTime, r.runMinutes, r.downtimeMinutes, r.reasonOrRemarks,
      ].join('|');

  int planQty(DplDailyLogReport r) => r.rows.fold(0, (a, x) => a + x.planQty);

  group('what is loaded', () {
    test('every plan of the range has its parts, in two portions', () async {
      final server = _Server(145);
      final report = await load(server);

      expect(server.to('/manager/plans-with-items').map((r) => r.queryParameters['after_id']), [0, 100]);
      expect(server.to('/manager/plans-with-items').first.queryParameters['from'], '2026-12-01');
      expect(server.details, 0);
      expect(report.missing, isNull);
      expect({for (final r in report.rows) r.planId}, hasLength(145));
      // Only a plan that really has no parts shows none.
      expect({for (final r in report.rows.where((r) => r.partLabel == '-')) r.planId % 10}, {0});
    });

    test('a range that always fitted gives the same rows as before, on either server', () async {
      final now = await load(_Server(55));
      final before = await load(_Server(55)..old = true);

      expect(now.rows.map(line), before.rows.map(line));
      expect(now.missing, isNull);
      expect(before.missing, isNull);
      expect(now.rows.length, greaterThan(100));
    });

    test('a server without the new address: sixty plans have parts, the rest is named', () async {
      final server = _Server(100)..old = true;
      final report = await load(server);

      expect(server.details, 60);
      final missing = report.missing!;
      expect((missing.plans, missing.ofPlans), (40, 100));
      expect((missing.from, missing.to), (DateTime(2026, 12, 1), DateTime(2026, 12, 8)));
      expect(missing.advice, contains('shorter period'));
      expect(report.rows.where((r) => r.partLabel == 'Parts not loaded').map((r) => r.planId).toSet(), hasLength(40));
      // The quantities are complete all the same.
      expect(planQty(report), planQty(await load(_Server(100))));
    });

    test('a portion that fails: the plans stay, and their parts are named as missing', () async {
      final report = await load(_Server(145)..failsFromPortion = 2);

      final missing = report.missing!;
      expect((missing.plans, missing.ofPlans), (45, 145));
      expect(missing.advice, contains('try again'));
      expect({for (final r in report.rows) r.planId}, hasLength(145));
      expect(planQty(report), planQty(await load(_Server(145))));
    });

    test('a server in trouble is not asked plan by plan as well', () async {
      final server = _Server(145)..failsFromPortion = 1;
      final report = await load(server);
      expect(server.details, 0);
      expect(report.missing!.plans, 145);
    });

    test('one plan whose details fail is named too', () async {
      final report = await load(_Server(20)..old = true..brokenDetails = {7});
      expect((report.missing!.plans, report.missing!.ofPlans), (1, 20));
      expect(report.missing!.advice, contains('try again'));
      expect(report.rows.singleWhere((r) => r.planId == 7).partLabel, 'Parts not loaded');
    });
  });

  group('the files', () {
    List<String> cells(Uint8List bytes) => [
          for (final row in Excel.decodeBytes(bytes).tables.values.first.rows)
            for (final cell in row)
              if (cell?.value != null) cell!.value.toString(),
        ];

    /// The words of a PDF, read from its compressed pages.
    String words(Uint8List pdf) {
      final raw = latin1.decode(pdf);
      final out = StringBuffer();
      for (final m in RegExp(r'stream\r?\n').allMatches(raw)) {
        if (m.start >= 3 && raw.substring(m.start - 3, m.start) == 'end') continue;
        final end = raw.indexOf('endstream', m.end);
        try {
          final page = latin1.decode(zlib.decode(pdf.sublist(m.end, end)));
          out.writeAll(RegExp(r'\(((?:[^()\\]|\\.)*)\)').allMatches(page).map((w) => w.group(1)), ' ');
        } catch (_) {/* a font or an image */}
      }
      return out.toString().replaceAll(RegExp(r'\s+'), ' ').replaceAllMapped(RegExp(r'\\([()])'), (m) => m[1]!);
    }

    test('hold every plan and no warning when nothing is missing', () async {
      final report = await load(_Server(145));
      final excel = cells(DplDailyLogExporter.buildExcel(report));
      final pdf = words(await DplDailyLogExporter.buildPdf(report));

      for (final plan in [1, 61, 99, 101, 144]) {
        expect(excel.where((c) => c.contains('PN-$plan-1')), hasLength(1));
        expect(pdf, contains('PN-$plan-1'));
      }
      expect(excel.join(' '), isNot(contains('Not complete')));
      expect(pdf, isNot(contains('Not complete')));
    });

    test('say at the top what is missing', () async {
      final report = await load(_Server(100)..old = true);
      const note = 'Not complete: the parts of 40 of 100 plans are missing (1 Dec 2026 to 8 Dec 2026).';

      final excel = cells(DplDailyLogExporter.buildExcel(report));
      expect(excel.indexWhere((c) => c.startsWith(note)), inInclusiveRange(1, 4));
      expect(excel.where((c) => c == 'Parts not loaded'), hasLength(40));

      final pdf = words(await DplDailyLogExporter.buildPdf(report));
      expect(pdf, contains(note));
      expect(pdf.indexOf(note), lessThan(pdf.indexOf('Plan total')));
    });
  });

  group('the screen', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester tester, _Server server) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: overrides(server), child: const MaterialApp(home: DplReportsScreen())),
      );
      await settle(tester);
      await tester.tap(find.text('Daily Log'));
      await settle(tester);
    }

    testWidgets('says what is missing above the days', (tester) async {
      await open(tester, _Server(100)..old = true);
      expect(find.textContaining('the parts of 40 of 100 plans are missing'), findsOneWidget);
      expect(find.textContaining('Choose a shorter period'), findsOneWidget);
    });

    testWidgets('says nothing when all is there', (tester) async {
      // Few plans: Dio reads a large answer in an isolate, which a widget test
      // does not wait for.
      await open(tester, _Server(20));
      expect(find.textContaining('PN-'), findsWidgets);
      expect(find.textContaining('are missing'), findsNothing);
    });
  });
}
