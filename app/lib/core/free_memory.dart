import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

/// Hands memory Android still counts as this app's, but nothing uses, back to
/// the system: blocks the allocator keeps after a free, and program code that
/// ran once, such as start-up or the web engine after an HTML page closed.
/// Code in use is mapped again from the file cache on its next call.
///
/// [delay] lets the current burst end, and a later call starts the wait again.
/// macOS does this by itself, see LSEnvironment in its Info.plist.
void releaseUnusedMemory([Duration delay = const Duration(seconds: 2)]) {
  if (!Platform.isAndroid) return;
  _wait?.cancel();
  // It takes some milliseconds: never on the thread that draws.
  _wait = Timer(delay, () => unawaited(Isolate.run(_release).catchError((Object _) {})));
}

Timer? _wait;

void _release() {
  final libc = DynamicLibrary.open('libc.so');
  final mallopt = libc.lookupFunction<Int Function(Int, Int), int Function(int, int)>('mallopt');
  // M_PURGE_ALL, or M_PURGE before Android 14. An older system answers 0.
  if (mallopt(-104, 0) == 0) mallopt(-101, 0);

  final madvise = libc.lookupFunction<Int Function(Pointer<Void>, Size, Int), int Function(Pointer<Void>, int, int)>('madvise');
  for (final (start, end) in packagedCode(File('/proc/self/maps').readAsLinesSync())) {
    madvise(Pointer.fromAddress(start), end - start, 4); // MADV_DONTNEED
  }
}

/// The address ranges of program code from installed packages. Only these are
/// safe to drop: never written, and never unloaded while the app runs.
Iterable<(int, int)> packagedCode(List<String> maps) sync* {
  final code = RegExp(r'^([0-9a-f]+)-([0-9a-f]+) r-xp .* (/data/app/.*|/.*\.apk)$');
  for (final line in maps) {
    final found = code.firstMatch(line);
    if (found != null) yield (int.parse(found[1]!, radix: 16), int.parse(found[2]!, radix: 16));
  }
}
