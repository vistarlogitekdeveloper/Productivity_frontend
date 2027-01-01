import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/vistar_app.dart';

/// The signed-in identity the launcher names to a sibling Vistar app.
///
/// No password: the person signs in to each app with their account there.
@immutable
class VistarSsoIdentity {
  final String email;
  final String name;
  final String role;

  const VistarSsoIdentity({
    required this.email,
    required this.name,
    required this.role,
  });
}

/// Builds and opens the link of a Vistar app.
///
/// ## The contract
///
/// Every tile opens `<app url>` carrying:
///
/// | param   | meaning                                                     |
/// |---------|-------------------------------------------------------------|
/// | `vsso`  | base64url JSON envelope — identity and audience             |
/// | `email` | flat e-mail hint, for apps that only prefill their form      |
/// | `src`   | always `vistar-workspace`, so targets can log the origin     |
///
/// The `vsso` envelope decodes to:
///
/// ```json
/// {"v":2,"src":"vistar-workspace","app":"kra","sub":"person@example.com",
///  "name":"…","role":"VISTAR_WORKSPACE","iat":1770000000,"exp":1770000060}
/// ```
///
/// ## It proves nothing
///
/// The envelope is encoded, not signed: anybody can write one. An app may use
/// it to fill in its login form, never to sign somebody in. It used to carry
/// the password the person had typed, in the address, where it lands in the
/// access logs of every app; no app ever read it. Signing in once for all apps
/// needs a token signed by the server instead (see `SSO_RECEIVER.md`).
class VistarSsoHandoff {
  const VistarSsoHandoff();

  /// Value of the `src` param — lets target apps distinguish a portal
  /// hand-off from a normal visit in their logs.
  static const String source = 'vistar-workspace';

  /// How long a hand-off stays valid, in seconds. It only has to cover a tab
  /// opening, and a URL outlives the click.
  static const int ttlSeconds = 60;

  static const String envelopeParam = 'vsso';
  static const String emailParam = 'email';
  static const String sourceParam = 'src';

  /// The exact URL a tile opens.
  ///
  /// Query transport preserves any params already on the app's URL and
  /// merges the hand-off on top. Fragment transport leaves the query
  /// untouched and writes `#<hashRoute>?vsso=…` instead, keeping the
  /// envelope off the wire.
  Uri buildUrl(VistarApp app, VistarSsoIdentity identity, {DateTime? now}) {
    final base = Uri.parse(app.url);
    if (app.sso == VistarSsoMode.plain) return base;

    final envelope = _issueToken(app, identity, now ?? DateTime.now());

    switch (app.transport) {
      case VistarSsoTransport.query:
        final params = Map<String, String>.from(base.queryParameters)
          ..[envelopeParam] = envelope
          ..[emailParam] = identity.email
          ..[sourceParam] = source;
        return base.replace(queryParameters: params);

      case VistarSsoTransport.fragment:
        final route = app.hashRoute.startsWith('/')
            ? app.hashRoute
            : '/${app.hashRoute}';
        final handoff = Uri(
          queryParameters: <String, String>{
            envelopeParam: envelope,
            emailParam: identity.email,
            sourceParam: source,
          },
        ).query;
        return base.replace(fragment: '$route?$handoff');
    }
  }

  /// Opens [app] in a new browser tab (web) or the device browser
  /// (Android / iOS). Returns `false` when the platform refused to open
  /// the link — typically a blocked pop-up.
  Future<bool> open(VistarApp app, VistarSsoIdentity identity) {
    return launchUrl(
      buildUrl(app, identity),
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_blank',
    );
  }

  String _issueToken(VistarApp app, VistarSsoIdentity identity, DateTime now) {
    final issuedAt = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    final envelope = <String, dynamic>{
      'v': 2,
      'src': source,
      'app': app.id,
      'sub': identity.email,
      'name': identity.name,
      'role': identity.role,
      'iat': issuedAt,
      'exp': issuedAt + ttlSeconds,
    };
    // base64url without `=` padding so the value stays URL-clean.
    return base64Url
        .encode(utf8.encode(jsonEncode(envelope)))
        .replaceAll('=', '');
  }
}

final vistarSsoHandoffProvider = Provider<VistarSsoHandoff>(
  (ref) => const VistarSsoHandoff(),
);
