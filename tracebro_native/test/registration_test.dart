import 'package:flutter_test/flutter_test.dart';
import 'package:tracebro/native_bridge.dart';
import 'package:tracebro_native/tracebro_native.dart';

// No binding here: Flutter's generated registrant calls registerWith before
// main, so registration must not touch the binary messenger.
void main() {
  test('registration works before the Flutter binding exists', () {
    TracebroNativeAndroid.registerWith();
    expect(NativeCrashBridge.instance, isA<TracebroNativeAndroid>());
    TracebroNativeIOS.registerWith();
    expect(NativeCrashBridge.instance, isA<TracebroNativeIOS>());
  });
}
