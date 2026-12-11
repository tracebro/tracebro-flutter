import 'package:flutter_test/flutter_test.dart';
import 'package:tracebro/tracebro.dart';

void main() {
  const tracebroDsn = String.fromEnvironment('TRACEBRO_DSN');
  const legacyDsn = String.fromEnvironment('WASMWATCH_DSN');
  const release = String.fromEnvironment('TRACEBRO_RELEASE');
  const environment = String.fromEnvironment('TRACEBRO_ENVIRONMENT');
  final useNewDsn = tracebroDsn.isNotEmpty;

  for (final (name, expected, skip) in [
    ('TRACEBRO_DSN wins over WASMWATCH_DSN', tracebroDsn,
        !useNewDsn || legacyDsn.isEmpty),
    ('empty TRACEBRO_DSN falls back to WASMWATCH_DSN', legacyDsn,
        useNewDsn || legacyDsn.isEmpty),
  ]) {
    test(name, () async {
      addTearDown(Tracebro.close);
      await Tracebro.init();
      expect(Tracebro.hub.client.options.dsn, expected);
    }, skip: skip);
  }

  final dsn = useNewDsn ? tracebroDsn : legacyDsn;
  test('dart-define DSN, release and environment reach captured events',
      () async {
    final events = <ErrorEvent>[];
    try {
      await Tracebro.init(appRunner: () async {
        final client = Tracebro.hub.client;
        expect(client.options.dsn, dsn);
        // Retain detected metadata while replacing delivery with an in-memory sink.
        client.options = TracebroOptions(
          dsn: client.options.dsn,
          release: client.options.release,
          environment: client.options.environment,
          beforeSend: (event) {
            events.add(event);
            return null;
          },
        );
        await Tracebro.captureException(StateError('defined metadata'));
      });
      expect(events.single.release, release);
      expect(events.single.environment, environment);
    } finally {
      await Tracebro.close();
    }
  }, skip: dsn.isEmpty || release.isEmpty || environment.isEmpty);
}
