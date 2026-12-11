@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:test/test.dart';
import 'package:tracebro/tracebro.dart';
import 'package:tracebro/src/wasm/release_web.dart';

void main() {
  tearDown(() {
    for (final key in [
      '__TRACEBRO_DEBUG_ID__',
      '__WASMWATCH_DEBUG_ID__',
      '__TRACEBRO_RELEASE__',
      '__WASMWATCH_RELEASE__',
    ]) {
      globalContext.delete(key.toJS);
    }
  });

  test('a page with only the 0.8.x debug id still has a debug id', () {
    globalContext['__WASMWATCH_DEBUG_ID__'] =
        'c1356a64-6a6f-74c8-aa92-b12ec275a2f9'.toJS;
    expect(extractWasmDebugId(), 'c1356a64-6a6f-74c8-aa92-b12ec275a2f9');
  });

  test('web metadata prefers Tracebro and falls back when it is empty', () {
    globalContext['__WASMWATCH_DEBUG_ID__'] = 'legacy-id'.toJS;
    globalContext['__TRACEBRO_DEBUG_ID__'] = 'current-id'.toJS;
    globalContext['__WASMWATCH_RELEASE__'] = 'legacy-release'.toJS;
    globalContext['__TRACEBRO_RELEASE__'] = 'current-release'.toJS;
    expect(extractWasmDebugId(), 'current-id');
    expect(getWindowRelease(), 'current-release');
    globalContext['__TRACEBRO_DEBUG_ID__'] = ''.toJS;
    globalContext['__TRACEBRO_RELEASE__'] = ''.toJS;
    expect(extractWasmDebugId(), 'legacy-id');
    expect(getWindowRelease(), 'legacy-release');
  });

  test('a page without the global has no id', () {
    expect(extractWasmDebugId(), isNull);
  });
}
