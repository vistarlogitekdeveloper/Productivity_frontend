import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_provider.dart';

/// Reads who is signed in before anything is drawn.
///
/// It comes from this device and takes milliseconds. Without it the router
/// opens on the login page and jumps to the person's own screen a moment
/// later; a splash of 2.2 seconds used to hide that.
Future<void> restoreSession(ProviderContainer container) async {
  try {
    await container.read(authControllerProvider.future);
  } catch (_) {
    // The router handles an unreadable session: it opens on the login page.
  }
}

/// Lets the first picture out once [ready] is done, and after [limit] at the
/// latest. Until then the browser keeps showing the logo in web/index.html, and
/// a phone its own start screen, instead of text in the wrong letters.
///
/// The caller has called [WidgetsBinding.deferFirstFrame] before.
void showWhen(
  WidgetsBinding binding,
  Future<void> ready, {
  Duration limit = const Duration(seconds: 3),
}) {
  var shown = false;
  void show() {
    if (shown) return;
    shown = true;
    binding.allowFirstFrame();
  }

  final late = Timer(limit, show);
  ready.catchError((Object _) {}).whenComplete(() {
    late.cancel();
    show();
  });
}
