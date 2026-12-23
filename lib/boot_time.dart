import 'dart:ffi';
import 'dart:io';

/// Counts since the phone started, also while it sleeps, which a [Stopwatch]
/// does not do on Android. Null where a [Stopwatch] is good enough.
Duration Function()? bootTime() {
  if (!Platform.isAndroid) return null;
  final libc = DynamicLibrary.process();
  final space = libc
      .lookupFunction<
        Pointer<IntPtr> Function(IntPtr),
        Pointer<IntPtr> Function(int)
      >('malloc')(2 * sizeOf<IntPtr>());
  final read = libc
      .lookupFunction<
        Int Function(Int, Pointer<IntPtr>),
        int Function(int, Pointer<IntPtr>)
      >('clock_gettime');
  Duration now() {
    const bootTime = 7; // CLOCK_BOOTTIME
    if (read(bootTime, space) != 0) throw StateError('clock_gettime');
    // Seconds and nanoseconds, each as wide as a pointer.
    return Duration(seconds: space[0], microseconds: space[1] ~/ 1000);
  }

  now(); // Fails here, if at all.
  return now;
}
