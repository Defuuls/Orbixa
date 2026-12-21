import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbixa/platform/device_performance.dart';

void main() {
  test('Apple Silicon keeps a larger decode and scroll budget than Tensor', () {
    final apple = DevicePerformance.forClass(DeviceClass.appleSilicon);
    final tensor = DevicePerformance.forClass(DeviceClass.tensorAndroid);

    expect(apple.imageCacheBytes, 256 * 1024 * 1024);
    expect(apple.scrollCacheExtent, greaterThan(tensor.scrollCacheExtent));
    expect(apple.maxDecodeEdge, greaterThan(tensor.maxDecodeEdge));
    expect(tensor.imageCacheBytes, 192 * 1024 * 1024);
    final pad = DevicePerformance.forClass(DeviceClass.applePad);
    expect(pad.imageCacheBytes, greaterThan(apple.imageCacheBytes));
    expect(pad.scrollCacheExtent, greaterThan(apple.scrollCacheExtent));
    expect(pad.maxDecodeEdge, greaterThan(apple.maxDecodeEdge));
    expect(apple.capDecode(4000), apple.maxDecodeEdge);
    expect(tensor.capDecode(4000), tensor.maxDecodeEdge);
    expect(tensor.capDecode(800), 800);
    final debian = DevicePerformance.forClass(DeviceClass.debianDesktop);
    expect(debian.maxDecodeEdge, greaterThan(pad.maxDecodeEdge));
    expect(debian.maxDecodeEdge, 5120);
    expect(debian.imageCacheBytes, greaterThan(pad.imageCacheBytes));
    expect(debian.capDecode(8000), 5120);
  });

  test('classify maps Apple and Android separately from other hosts', () {
    expect(
      DevicePerformance.classify(apple: true, android: false),
      DeviceClass.appleSilicon,
    );
    expect(
      DevicePerformance.classify(apple: true, android: false, pad: true),
      DeviceClass.applePad,
    );
    expect(
      DevicePerformance.classify(apple: false, android: true),
      DeviceClass.tensorAndroid,
    );
    expect(
      DevicePerformance.classify(apple: false, android: false),
      DeviceClass.other,
    );
    expect(
      DevicePerformance.classify(apple: false, android: false, linux: true),
      DeviceClass.debianDesktop,
    );
    expect(
      DevicePerformance.isDebianDesktopViewport(const Size(1600, 1000)),
      isTrue,
    );
    expect(
      DevicePerformance.isDebianDesktopViewport(const Size(420, 800)),
      isFalse,
    );
  });

  test('large macOS windows classify as Debian desktop budgets', () {
    expect(
      DevicePerformance.classify(
        apple: true,
        android: false,
        pad: true,
        appleDesktop: true,
      ),
      DeviceClass.debianDesktop,
    );
    final desktop = DevicePerformance.forClass(DeviceClass.debianDesktop);
    final pad = DevicePerformance.forClass(DeviceClass.applePad);
    expect(desktop.maxDecodeEdge, greaterThan(pad.maxDecodeEdge));
    expect(desktop.imageCacheBytes, greaterThan(pad.imageCacheBytes));
  });
}
