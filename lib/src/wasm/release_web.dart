import 'dart:js_interop';

@JS('window.__TRACEBRO_RELEASE__')
external JSString? get _windowRelease;

@JS('window.__WASMWATCH_RELEASE__')
external JSString? get _legacyWindowRelease;

String? getWindowRelease() =>
    _readRelease(() => _windowRelease) ??
    _readRelease(() => _legacyWindowRelease);

String? _readRelease(JSString? Function() read) {
  try {
    final value = read()?.toDart;
    return value?.isNotEmpty == true ? value : null;
  } on Object {
    return null;
  }
}
