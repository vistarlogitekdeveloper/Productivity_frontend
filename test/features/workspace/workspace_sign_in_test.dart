import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/data/repositories/local_storage_repository.dart';
import 'package:productivity_tracker/features/auth/auth_provider.dart';
import 'package:productivity_tracker/features/auth/login_screen.dart';
import 'package:productivity_tracker/features/auth/force_password_change_screen.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_api_service.dart';
import 'package:productivity_tracker/features/dpl/core/dpl_organization_provider.dart';
import 'package:productivity_tracker/features/dpl/models/dpl_organization.dart';
import 'package:productivity_tracker/features/workspace/workspace_screen.dart';
import 'package:productivity_tracker/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Vistar Workspace opens for an account of the server with the role
/// `vistar_workspace`. The app knows no address and no password itself.

class _Server implements HttpClientAdapter {
  _Server({this.accepts = true, this.mustChange = false});

  final bool accepts;
  final bool mustChange;
  final List<RequestOptions> seen = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    seen.add(options);
    final body = accepts
        ? {
            'success': true,
            'data': {
              'token': 'made-up-token',
              'user': {
                'id': 5,
                'name': 'Made-up Person',
                'email': 'person@example.com',
                'role': 'vistar_workspace',
                'organization': {'id': 1, 'code': 'X', 'name': 'Made-up plant'},
                'must_change_password': mustChange,
                'permissions': <String>[],
              },
            },
          }
        : {'success': false, 'error': 'Invalid credentials', 'code': 'INVALID_CREDENTIALS'};
    return ResponseBody.fromString(
      jsonEncode(body),
      accepts ? 200 : 401,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  /// Signs in, then opens the app the way a reload of the page does.
  Future<_Server> signIn(WidgetTester tester, _Server server) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(AsyncValue.data(prefs)),
        dplApiServiceProvider.overrideWithValue(
          DplApiService(Dio(BaseOptions(baseUrl: 'https://example.invalid'))..httpClientAdapter = server),
        ),
        dplOrganizationListProvider.overrideWith(
          (ref) async => const [DplOrganization(id: 1, code: 'X', name: 'Made-up plant')],
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      await container.read(authControllerProvider.future);
      await container
          .read(authControllerProvider.notifier)
          .loginDpl('person@example.com', 'typed', organizationId: 1);
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const ProductionMonitoringApp()),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return server;
  }

  testWidgets('an account of the server with the role opens the launcher', (tester) async {
    final server = await signIn(tester, _Server());

    expect(server.seen.first.path, '/auth/login');
    expect(find.byType(WorkspaceScreen), findsOneWidget);
    expect(find.text('Made-up'), findsOneWidget); // Welcome back, …
  });

  testWidgets('a password an administrator chose has to be changed first', (tester) async {
    await signIn(tester, _Server(mustChange: true));
    expect(find.byType(ForcePasswordChangeScreen), findsOneWidget);
    expect(find.byType(WorkspaceScreen), findsNothing);
  });

  testWidgets('without such an account nobody gets in', (tester) async {
    final server = await signIn(tester, _Server(accepts: false));
    expect(server.seen, hasLength(1));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(WorkspaceScreen), findsNothing);
  });
}
