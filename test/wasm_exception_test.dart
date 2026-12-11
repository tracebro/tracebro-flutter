@TestOn('browser')
library;

import 'dart:js_interop';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;
import 'package:tracebro/src/web/wasm_exception.dart';

@JS('window.__wasmwatchRethrow')
external set legacyRethrowHelper(JSFunction? value);
@JS('window.__wasmwatchRethrow')
external JSFunction? get legacyRethrowHelper;

@JS('window.__tracebroRethrow')
external set rethrowHelper(JSFunction? value);
@JS('window.__tracebroRethrow')
external JSFunction? get rethrowHelper;

void main() {
  setUp(() {
    final previous = rethrowHelper;
    final previousLegacy = legacyRethrowHelper;
    addTearDown(() {
      rethrowHelper = previous;
      legacyRethrowHelper = previousLegacy;
    });
    rethrowHelper = null;
    legacyRethrowHelper = null;
  });

  test('ignores null, plain values, and missing helper', () {
    expect(hasWasmRethrowHelper, isFalse);
    expect(unwrapWasmException(null), isNull);
    expect(unwrapWasmException('ordinary'.toJS), isNull);
  });

  test('detects the helper when only the 0.8.x global exists', () {
    legacyRethrowHelper = ((JSAny? _) {}).toJS;
    expect(rethrowHelper, isNull);
    expect(hasWasmRethrowHelper, isTrue);
  });

  test('legacy-only rethrow helper recovers the Dart exception and throw stack', () {
    // A Dart callback used as a rethrow helper would not test JS re-entry.
    // Load the inline script emitted by the 0.8.x uploader.
    final script = web.HTMLScriptElement()
      ..text = 'window.__wasmwatchRethrow=function(e){throw e};';
    web.document.head!.appendChild(script);
    addTearDown(() => script.remove());
    (Object, StackTrace)? recovered;
    final listener = ((web.Event event) {
      final error = event as web.ErrorEvent;
      recovered = unwrapWasmException(error.error);
      event.preventDefault();
    }).toJS;
    web.window.addEventListener('error', listener);
    addTearDown(() => web.window.removeEventListener('error', listener));
    final void Function(web.Event) throwing = (web.Event _) {
      throw StateError('escaped from JS callback');
    };
    final callback = throwing.toJS;
    final target = web.EventTarget();
    target.addEventListener('tracebro-test', callback);
    target.dispatchEvent(web.Event('tracebro-test'));
    expect(recovered, isNotNull);
    expect(recovered!.$1, isA<StateError>());
    expect(recovered!.$1.toString(), contains('escaped from JS callback'));
    expect(recovered!.$2.toString(), isNotEmpty);
  }, skip: !kIsWasm ? 'Requires flutter test --platform chrome --wasm' : false);
}
