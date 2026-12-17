import 'package:flutter_test/flutter_test.dart';
import 'package:modori/core/free_memory.dart';

void main() {
  test('only unwritten code of installed packages is dropped', () {
    const package = '/data/app/~~a==/org.example-b==/base.apk';
    expect(
      packagedCode([
        '1000-3000 r-xp 00a7e000 fe:35 163866                         $package',
        '3000-4000 r--p 00a80000 fe:35 163866                         $package',
        '4000-5000 rw-p 00a81000 fe:35 163866                         $package',
        '5000-7000 r-xp 008dc000 fe:35 163844                         /product/app/Trichrome/Trichrome.apk',
        '7000-8000 r-xp 00000000 fe:35 1                              /apex/com.android.runtime/lib64/bionic/libc.so',
        '8000-9000 r-xp 00000000 00:00 0                              [anon:jit]',
        '9000-a000 r-xp 00000000 00:00 0 ',
      ]),
      [(0x1000, 0x3000), (0x5000, 0x7000)],
    );
  });
}
