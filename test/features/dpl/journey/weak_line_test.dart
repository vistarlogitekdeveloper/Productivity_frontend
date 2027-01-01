import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/data/models/user_model.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/auth/auth_provider.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_permissions_provider.dart';
import 'package:productivity_tracker/features/dpl/journey/screens/driver_home_screen.dart';
import 'package:productivity_tracker/features/dpl/journey/screens/driver_trip_screen.dart';
import 'package:productivity_tracker/features/dpl/journey/screens/qre_home_screen.dart';
import 'package:productivity_tracker/features/dpl/journey/screens/security_home_screen.dart';
import 'package:productivity_tracker/features/dpl/journey/widgets/trip_journey_drawer.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A driver stands at a gate with a weak line. What was on the screen stays
/// there when a refresh fails; it goes only when the server says so.
///
/// Real screens over the real [DplApiService], with a stand-in server.

enum _Line { up, down, broken, proxy404 }

class _Server implements HttpClientAdapter {
  _Line line = _Line.up;

  /// A refusal by our own server: status and code.
  (int, String)? refusal;

  String tripStatus = 'fulfilled';
  int driverId = 42;
  List<String> events = [];

  Map<String, Object?> get _trip => {
        'id': 7,
        'trip_number': 12,
        'plant_code': 'P1',
        'plant_name': 'Made-up plant',
        'vehicle_no': 'MH00XX0000',
        'status': tripStatus,
        'driver_user_id': driverId,
        'driver_name': 'Made-up driver',
      };

  List<Map<String, Object?>> get _events => [
        for (final (i, e) in events.indexed)
          {'id': i + 1, 'event': e, 'occurred_at': '2026-12-15T05:0$i:00.000Z'},
      ];

  Object _answer(RequestOptions o) {
    if (o.path.endsWith('/consolidated-slip')) {
      return {'trip': _trip, 'slips': const <Object>[], 'qr_token': 'made-up-qr', 'events': _events};
    }
    if (o.path.endsWith('/journey')) return {'events': _events};
    if (o.path.endsWith('/tata-gate-out')) {
      events = [...events, 'tata_gate_out'];
      line = _Line.down; // the line drops right after the step is recorded
      return {'event': _events.last, 'trip': _trip};
    }
    return {
      'trips': [_trip],
    };
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ResponseBody json(int status, Object body) => ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
    switch (line) {
      case _Line.down:
        throw DioException.connectionError(requestOptions: options, reason: 'no line');
      case _Line.broken:
        return json(500, {'success': false, 'error': 'boom'});
      case _Line.proxy404:
        return ResponseBody.fromString('404 page not found', 404);
      case _Line.up:
        break;
    }
    if (refusal case (final status, final code)) {
      return json(status, {'success': false, 'error': 'Refused: $code', 'code': code});
    }
    return json(200, {'success': true, 'data': _answer(options)});
  }

  @override
  void close({bool force = false}) {}
}

class _Driver extends AuthController {
  @override
  UserModel? build() => UserModel(id: '42', username: 'driver', name: 'Made-up driver', role: 'DPL_DRIVER');
}

class _NoExtraTools extends DplPermissionsController {
  @override
  DplPermissions build() => DplPermissions.of(const <String>[]);
}

void main() {
  late _Server server;
  late SharedPreferences prefs;

  final qr = find.byType(QrImageView);
  final stale = find.textContaining(RegExp(r'Not refreshed since \d{1,2}:\d{2} [AP]M'));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.invalid'))..httpClientAdapter = server;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
          dplApiServiceProvider.overrideWithValue(DplApiService(dio)),
          authControllerProvider.overrideWith(_Driver.new),
          dplPermissionsProvider.overrideWith(_NoExtraTools.new),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    await settle(tester);
  }

  /// The next refresh the screen does by itself.
  Future<void> nextPoll(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 15));
    await settle(tester);
  }

  group('the driver\'s trip', () {
    for (final line in [_Line.down, _Line.broken, _Line.proxy404]) {
      testWidgets('stays with its QR when a refresh in the background fails (${line.name})', (tester) async {
        await open(tester, const DriverTripScreen(tripId: 7));
        expect(qr, findsOneWidget);
        expect(stale, findsNothing);

        server.line = line;
        await nextPoll(tester);

        expect(qr, findsOneWidget);
        expect(find.text('Trip #12'), findsWidgets);
        expect(stale, findsOneWidget);
        expect(find.text('Retry'), findsNothing);
      });
    }

    testWidgets('the small line goes by itself when the line is back', (tester) async {
      await open(tester, const DriverTripScreen(tripId: 7));
      server.line = _Line.down;
      await nextPoll(tester);
      expect(stale, findsOneWidget);

      server.line = _Line.up;
      server.events = ['gate_out'];
      await nextPoll(tester);

      expect(stale, findsNothing);
      expect(find.text('Scan LECI barcode'), findsOneWidget);
    });

    testWidgets('stays while and after the driver refreshes by hand', (tester) async {
      await open(tester, const DriverTripScreen(tripId: 7));
      server.line = _Line.down;

      await tester.tap(find.byTooltip('Refresh'));
      await tester.pump();
      expect(qr, findsOneWidget);
      await settle(tester);

      expect(qr, findsOneWidget);
      expect(stale, findsOneWidget);
    });

    testWidgets('a first load that fails shows the error, and the trip once the line is back', (tester) async {
      server.line = _Line.down;
      await open(tester, const DriverTripScreen(tripId: 7));
      expect(qr, findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.textContaining('Network error'), findsOneWidget);

      server.line = _Line.up;
      await nextPoll(tester);
      expect(qr, findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('goes when the trip was cancelled', (tester) async {
      await open(tester, const DriverTripScreen(tripId: 7));
      server.tripStatus = 'cancelled';
      await nextPoll(tester);

      expect(qr, findsNothing);
      expect(find.textContaining('Trip #12 was cancelled'), findsOneWidget);
    });

    testWidgets('goes when the trip was given to another driver', (tester) async {
      await open(tester, const DriverTripScreen(tripId: 7));
      server.driverId = 43;
      await nextPoll(tester);

      expect(qr, findsNothing);
      expect(find.textContaining('Trip #12 is now with another driver'), findsOneWidget);
    });

    testWidgets('a trip that is gone stays gone when the line drops after that', (tester) async {
      await open(tester, const DriverTripScreen(tripId: 7));
      server.driverId = 43;
      await nextPoll(tester);
      server.line = _Line.down;
      await nextPoll(tester);

      expect(qr, findsNothing);
      expect(find.textContaining('Trip #12 is now with another driver'), findsOneWidget);
    });

    testWidgets('is complete, without a QR, after the last scan', (tester) async {
      server.events = ['gate_out', 'tata_gate_in', 'tata_dock_in', 'tata_dock_out', 'tata_gate_out'];
      await open(tester, const DriverTripScreen(tripId: 7));
      expect(qr, findsOneWidget);
      server.events = [...server.events, 'gate_in'];
      await nextPoll(tester);

      expect(qr, findsNothing);
      expect(find.text('Trip complete'), findsOneWidget);
    });

    for (final (status, code) in [(403, 'FORBIDDEN_ROLE'), (404, 'NOT_FOUND')]) {
      testWidgets('goes when the server refuses it ($status)', (tester) async {
        await open(tester, const DriverTripScreen(tripId: 7));
        server.refusal = (status, code);
        await nextPoll(tester);

        expect(qr, findsNothing);
        expect(find.text('Refused: $code'), findsOneWidget);
      });
    }

    testWidgets('a step just recorded shows at once, even if the line drops then', (tester) async {
      server.events = ['gate_out', 'tata_gate_in', 'tata_dock_in', 'tata_dock_out'];
      await open(tester, const DriverTripScreen(tripId: 7));
      await tester.tap(find.text('Mark TATA Gate Out'));
      await settle(tester);
      await tester.tap(find.text('Confirm'));
      await settle(tester);

      expect(find.text('Mark TATA Gate Out'), findsNothing);
      expect(qr, findsOneWidget);
      expect(stale, findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // the message at the bottom
    });
  });

  group('the lists people pull down at a gate', () {
    for (final (name, screen) in <(String, Widget)>[
      ('driver', const DriverHomeScreen()),
      ('security', const SecurityHomeScreen()),
      ('QRE', const QreHomeScreen()),
    ]) {
      testWidgets('$name: stay when a refresh fails', (tester) async {
        await open(tester, screen);
        expect(find.textContaining('MH00XX0000'), findsOneWidget);
        expect(stale, findsNothing);

        server.line = _Line.down;
        await tester.fling(find.textContaining('MH00XX0000'), const Offset(0, 900), 2000);
        await settle(tester);

        expect(find.textContaining('MH00XX0000'), findsOneWidget);
        expect(stale, findsOneWidget);

        server.line = _Line.up;
        await tester.fling(find.textContaining('MH00XX0000'), const Offset(0, 900), 2000);
        await settle(tester);
        expect(stale, findsNothing);
      });

      testWidgets('$name: a first load that fails says so', (tester) async {
        server.line = _Line.down;
        await open(tester, screen);
        expect(find.textContaining('Network error'), findsOneWidget);
        // Not "0 trips waiting" when nobody knows how many there are.
        final waiting = find.ancestor(of: find.textContaining('Trips waiting at'), matching: find.byType(Row));
        expect(find.descendant(of: waiting, matching: find.text('0')), findsNothing);
      });
    }

    testWidgets('the journey sheet stays too', (tester) async {
      server.events = ['gate_out'];
      await open(tester, const Scaffold(body: TripJourneyDrawer(tripId: 7, tripNumber: 12)));
      final steps = find.byIcon(Icons.check);
      expect(steps, findsOneWidget);

      server.line = _Line.down;
      await tester.tap(find.byTooltip('Refresh'));
      await settle(tester);
      expect(steps, findsOneWidget);
      expect(stale, findsOneWidget);
    });
  });
}
