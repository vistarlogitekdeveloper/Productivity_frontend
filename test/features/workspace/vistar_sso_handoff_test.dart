import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/features/workspace/data/vistar_app_catalog.dart';
import 'package:productivity_tracker/features/workspace/models/vistar_app.dart';
import 'package:productivity_tracker/features/workspace/services/vistar_sso_handoff.dart';

void main() {
  const handoff = VistarSsoHandoff();
  const identity = VistarSsoIdentity(
    email: 'person@example.com',
    name: 'Made-up Person',
    role: 'VISTAR_WORKSPACE',
  );

  /// Pulls the envelope from wherever the transport put it — query, or the
  /// query inside the hash route. Mirrors what a receiver has to do.
  Map<String, String> handoffParams(Uri uri) {
    if (uri.queryParameters.containsKey(VistarSsoHandoff.envelopeParam)) {
      return uri.queryParameters;
    }
    final parts = uri.fragment.split('?');
    return parts.length > 1 ? Uri.splitQueryString(parts[1]) : const {};
  }

  Map<String, dynamic> decodeEnvelope(Uri uri) {
    final raw = handoffParams(uri)[VistarSsoHandoff.envelopeParam]!;
    // base64url padding is stripped when the token is minted.
    final padded = raw.padRight((raw.length + 3) & ~3, '=');
    return jsonDecode(utf8.decode(base64Url.decode(padded)))
        as Map<String, dynamic>;
  }

  group('VistarSsoHandoff.buildUrl', () {
    const app = VistarApp(
      id: 'kra',
      name: 'KRA',
      tagline: 'Goals.',
      url: 'https://kra.flutter-developer.workers.dev/',
      category: 'People',
      icon: Icons.track_changes_outlined,
      accent: <Color>[Color(0xFFC018C0), Color(0xFFE0218A)],
    );

    test('keeps the app origin and path untouched', () {
      final uri = handoff.buildUrl(app, identity);
      expect(uri.host, 'kra.flutter-developer.workers.dev');
      expect(uri.scheme, 'https');
      expect(uri.path, '/');
    });

    test('carries the identity, audience and a short expiry', () {
      final now = DateTime.utc(2026, 8, 8, 10, 0, 0);
      final uri = handoff.buildUrl(app, identity, now: now);
      final envelope = decodeEnvelope(uri);

      expect(envelope['v'], 2);
      expect(envelope['sub'], identity.email);
      expect(envelope['name'], identity.name);
      expect(envelope['role'], identity.role);
      expect(envelope['app'], 'kra');
      expect(envelope['src'], VistarSsoHandoff.source);
      expect(
        envelope['exp'] as int,
        (envelope['iat'] as int) + VistarSsoHandoff.ttlSeconds,
      );
      expect(envelope['iat'], now.millisecondsSinceEpoch ~/ 1000);
    });

    test('never carries a password: an address ends up in logs', () {
      final uri = handoff.buildUrl(app, identity);
      expect(uri.queryParameters.keys, {'vsso', 'email', 'src'});
      expect(
        decodeEnvelope(uri).keys,
        {'v', 'src', 'app', 'sub', 'name', 'role', 'iat', 'exp'},
      );
    });

    test('fragment transport keeps the envelope off the wire', () {
      const viaFragment = VistarApp(
        id: 'kra',
        name: 'KRA',
        tagline: 'Goals.',
        url: 'https://kra.flutter-developer.workers.dev/',
        category: 'People',
        icon: Icons.track_changes_outlined,
        accent: <Color>[Color(0xFFC018C0), Color(0xFFE0218A)],
        transport: VistarSsoTransport.fragment,
        hashRoute: '/login',
      );
      final uri = handoff.buildUrl(viaFragment, identity);

      // Nothing sensitive in the part the server sees. Browsers never
      // transmit the fragment, so strip it and assert the remainder — the
      // actual request line — is free of the hand-off.
      final onTheWire = uri.removeFragment().toString();
      expect(uri.query, isEmpty);
      expect(onTheWire, isNot(contains('vsso')));
      expect(onTheWire, isNot(contains('email')));
      // ...and the receiver can still find it in the hash route.
      expect(uri.fragment, startsWith('/login?'));
      expect(decodeEnvelope(uri)['sub'], identity.email);
    });

    test('adds the flat email + src hints for simple targets', () {
      final uri = handoff.buildUrl(app, identity);
      expect(uri.queryParameters[VistarSsoHandoff.emailParam], identity.email);
      expect(
        uri.queryParameters[VistarSsoHandoff.sourceParam],
        VistarSsoHandoff.source,
      );
    });

    test('preserves query params already on the app URL', () {
      const withQuery = VistarApp(
        id: 'gate-app',
        name: 'Gate App',
        tagline: 'Gate register.',
        url: 'https://gate-app.flutter-developer.workers.dev/?plant=pune',
        category: 'Operations',
        icon: Icons.sensor_door_outlined,
        accent: <Color>[Color(0xFFC8102E), Color(0xFFF06000)],
      );
      final uri = handoff.buildUrl(withQuery, identity);
      expect(uri.queryParameters['plant'], 'pune');
      expect(
        uri.queryParameters.containsKey(VistarSsoHandoff.envelopeParam),
        isTrue,
      );
    });

    test('attaches nothing when the app opts out of the hand-off', () {
      const plain = VistarApp(
        id: 'plain',
        name: 'Plain',
        tagline: 'No SSO.',
        url: 'https://example.com/',
        category: 'Other',
        icon: Icons.link,
        accent: <Color>[Color(0xFF7A1FB0), Color(0xFF9B30C9)],
        sso: VistarSsoMode.plain,
      );
      expect(handoff.buildUrl(plain, identity).query, isEmpty);
    });
  });

  group('catalog', () {
    test('ids are unique — they are the SSO audience claim', () {
      final ids = kVistarAppCatalog.map((a) => a.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('every app points at an absolute https URL', () {
      for (final app in kVistarAppCatalog) {
        final uri = Uri.parse(app.url);
        expect(uri.scheme, 'https', reason: '${app.name} must be https');
        expect(uri.host, isNotEmpty, reason: '${app.name} needs a host');
      }
    });

    test('search matches on name, category and host', () {
      final pulse = kVistarAppCatalog.firstWhere((a) => a.id == 'vistar-pulse');
      expect(pulse.matches('pulse'), isTrue);
      expect(pulse.matches('OPERATIONS'), isTrue);
      expect(pulse.matches('productivity-frontend'), isTrue);
      expect(pulse.matches('sangopan'), isFalse);
      expect(pulse.matches('   '), isTrue);
    });
  });
}
