import 'dart:js_interop';

@JS('window.__TRACEBRO_DEBUG_ID__')
external JSString? get _windowDebugId;

@JS('window.__WASMWATCH_DEBUG_ID__')
external JSString? get _legacyWindowDebugId;

String? getWindowDebugId() =>
    _readDebugId(() => _windowDebugId) ??
    _readDebugId(() => _legacyWindowDebugId);

String? _readDebugId(JSString? Function() read) {
  try {
    final value = read()?.toDart;
    return value?.isNotEmpty == true ? value : null;
  } on Object {
    return null;
  }
}
