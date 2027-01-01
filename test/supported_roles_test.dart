import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:productivity_tracker/core/constants/app_constants.dart';

/// A role the app has a name and a home for, but does not count as its own, is
/// signed out again right after the sign-in. The auditor's was left out.
void main() {
  test('everybody with a role of this app may stay signed in', () {
    final source = File('lib/core/constants/app_constants.dart').readAsStringSync();
    final roles = RegExp(r"static const String role(?:Dpl|VistarWorkspace)\w* = '(\w+)'")
        .allMatches(source)
        .map((m) => m[1]!)
        .toList();
    expect(roles, containsAll([AppConstants.roleDplAuditor, AppConstants.roleDplDriver]));
    for (final role in roles) {
      expect(AppConstants.isSupportedSessionRole(role), isTrue, reason: role);
      expect(AppConstants.isSupportedSessionRole(role.toLowerCase()), isTrue, reason: role);
    }
  });

  test('the roles of the retired Productivity module may not', () {
    for (final role in ['ADMIN', 'SUPERVISOR', 'BRIN', 'OPERATOR', '']) {
      expect(AppConstants.isSupportedSessionRole(role), isFalse, reason: role);
    }
  });
}
