import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracebro/tracebro.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initializes without offline storage when preferences plugin is missing',
      () async {
    const channel = MethodChannel('plugins.flutter.io/shared_preferences');
    var storageCalls = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      storageCalls++;
      throw MissingPluginException('SharedPreferences unavailable on WASM');
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    addTearDown(Tracebro.close);

    await Tracebro.init(options: const TracebroOptions(
      dsn: 'https://test-key@ingest.example/api/1/test-project',
    ));

    expect(storageCalls, 1);
    expect(Tracebro.hub.client.offlineBuffer, isNull);
    await expectLater(Tracebro.hub.client.flushOffline(), completes);
  });
}
