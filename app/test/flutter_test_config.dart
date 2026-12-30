// Shared setup for every test file in this package.
//
// Preloads the bundled Google Fonts during setUpAll, before any widget tree
// exists. Bundled families resolve through FontLoader.load(), which makes the
// engine post a `flutter/systemFonts` message. If that message lands while a
// test's widget tree is alive but after its last pump, the scheduled
// system-fonts frame callback is still pending at teardown and
// flutter_test's `_verifyInvariants` fails with "An animation is still
// running even after the widget tree was disposed." Loading every bundled
// variant here (no listeners registered yet) keeps those messages out of the
// test bodies; later GoogleFonts calls hit the loaded-font cache and never
// touch the FontLoader again.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();

  try {
    // Only the variants actually bundled in pubspec.yaml: requesting a
    // non-bundled variant would throw once runtime fetching is disabled.
    for (final weight in <FontWeight>[
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ]) {
      GoogleFonts.fredoka(textStyle: TextStyle(fontWeight: weight));
      GoogleFonts.jura(textStyle: TextStyle(fontWeight: weight));
    }
    for (final weight in <FontWeight>[
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
      FontWeight.w800,
    ]) {
      GoogleFonts.baloo2(textStyle: TextStyle(fontWeight: weight));
    }
    GoogleFonts.notoSans(textStyle: const TextStyle(fontWeight: FontWeight.w400));

    // Surfaces (and lets us swallow) any preload error so a single missing
    // asset can't fail every test file; a missed font just loads lazily.
    await GoogleFonts.pendingFonts();
  } catch (error) {
    debugPrint('google_fonts preload failed: $error');
  }

  await testMain();
}
