import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Loads the bundled fonts once, before the tests of a file.
///
/// Otherwise the first widget test asks for them and ends before they are
/// there, which counts as an animation left running. It also means a layout
/// test measures the letters people see.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final weight in FontWeight.values.where((w) => w.value >= 400)) {
    GoogleFonts.manrope(fontWeight: weight);
  }
  GoogleFonts.bricolageGrotesque(fontWeight: FontWeight.w800);
  await GoogleFonts.pendingFonts();
  await testMain();
}
