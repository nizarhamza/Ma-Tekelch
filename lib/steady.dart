import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import 'boot_time.dart' if (dart.library.js_interop) 'boot_time_web.dart';

/// Stands in for the time that has really passed, in a test that also moves
/// the clock of the phone.
@visibleForTesting
DateTime Function()? steadyInTest;

final Duration Function() _passed = _counter();
final _start = DateTime.now().subtract(_passed());

Duration Function() _counter() {
  try {
    if (bootTime() case final counter?) return counter;
  } catch (_) {
    // Then the time asleep does not count.
  }
  final running = Stopwatch()..start();
  return () => running.elapsed;
}

/// For measuring how long something takes. Unlike [Clock.now] it never jumps
/// when somebody sets the clock of the phone.
DateTime steadyNow() {
  if (steadyInTest case final time?) return time();
  // A test brings its own clock.
  if (!identical(clock, const Clock())) return clock.now();
  return _start.add(_passed());
}
