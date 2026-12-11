import 'dart:convert';
import 'dart:io';
import 'artifact_identity.dart';
import 'source_context.dart';
import 'upload_client.dart';

export 'upload_client.dart' show uploadApiErrorMessage;

const uploadHelp = '''Upload Flutter Wasm source maps to Tracebro with pure Dart.
Usage: dart run tracebro:upload_sourcemaps [BUILD_DIR] [options]
BUILD_DIR defaults to build/web.
  --dsn DSN                  SDK DSN (or TRACEBRO_DSN)
  --upload-token TOKEN       Secret upload token wws_... (or TRACEBRO_UPLOAD_TOKEN)
  --upload-token-file FILE   Read the upload token from file
  --api-key KEY              Deprecated alias for --upload-token (or TRACEBRO_API_KEY)
  --api-key-file FILE        Read API key from file
  --project-id ID            Override project (or TRACEBRO_PROJECT_ID)
  --release RELEASE         Defaults to pubspec name@version (TRACEBRO_RELEASE)
  --package-root DIR         App directory containing pubspec.yaml
  --no-source-context        Skip embedding sources from disk
  --no-rewrite-paths         Preserve source paths
  --no-js-source-map         Do not upload main.dart.js.map
  --dry-run                  Prepare artifacts without network requests
  --debug-id ID              Assert artifact-derived ID
  --timeout-secs SECONDS     Processing timeout (default 300)
  --poll-interval-ms MS      Initial poll interval (default 250)
  --help                    Show this help
Legacy WASMWATCH_ environment variables still work as fallbacks.
Build first: flutter build web --wasm --source-maps --no-strip-wasm''';

void atomicWrite(File file, List<int> bytes) {
  final temp = File(
      '${file.path}.tracebro-$pid-${DateTime.now().microsecondsSinceEpoch}');
  try {
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(file.path);
  } finally {
    if (temp.existsSync()) temp.deleteSync();
  }
}

void injectGlobals(File file, String id, String release) {
  final original = file.readAsStringSync();
  var html = original;
  final missing = <String>[];
  for (final entry in {'DEBUG_ID': id, 'RELEASE': release}.entries) {
    final keys = ['__TRACEBRO_${entry.key}__', '__WASMWATCH_${entry.key}__'];
    final pattern = RegExp(
        '((?:window\\s*\\.\\s*(?:${keys.join('|')})\\s*=\\s*)+)'
        '(?:"(?:\\\\.|[^"\\\\])*"|\'(?:\\\\.|[^\'\\\\])*\')');
    final value = jsonEncode(entry.value)
        .replaceAll('<', r'\u003c')
        .replaceAll('>', r'\u003e')
        .replaceAll('&', r'\u0026');
    final existing = <String>{};
    html = html.replaceAllMapped(pattern, (match) {
      final assignment = match[1]!;
      existing.addAll(keys.where(assignment.contains));
      return '$assignment$value';
    });
    for (final key in keys.where((key) => !existing.contains(key))) {
      missing.add('window.$key = $value;');
    }
  }
  const newHelper = '__tracebroRethrow';
  const oldHelper = '__wasmwatchRethrow';
  RegExp helperAssignment(String name) => RegExp('window\\s*\\.\\s*$name\\s*=');
  final newAssignment = helperAssignment(newHelper);
  final oldAssignment = helperAssignment(oldHelper);
  final hasNew = newAssignment.hasMatch(html);
  final hasOld = oldAssignment.hasMatch(html);
  if (!hasNew && !hasOld) {
    missing.add('window.$newHelper=window.$oldHelper=function(e){throw e};');
  } else if (!hasNew) {
    html = html.replaceFirstMapped(
        oldAssignment, (match) => 'window.$newHelper=${match[0]}');
  } else if (!hasOld) {
    html = html.replaceFirstMapped(
        newAssignment, (match) => 'window.$oldHelper=${match[0]}');
  }
  if (missing.isNotEmpty) {
    final bootstrap = RegExp(r'<script\b[^>]*flutter_bootstrap\.js[^>]*>',
            caseSensitive: false)
        .firstMatch(html);
    final end =
        RegExp(r'</(?:head|body)>', caseSensitive: false).firstMatch(html);
    final pos = bootstrap?.start ?? end?.start ?? html.length;
    html =
        '${html.substring(0, pos)}<script>${missing.join()}</script>\n${html.substring(pos)}';
  }
  if (html != original) atomicWrite(file, utf8.encode(html));
}

Future<String> runUploadSourcemaps(List<String> args,
    {Map<String, String>? environment}) async {
  final env = environment ?? Platform.environment;
  final values = <String, String>{};
  final switches = <String>{};
  String? build;
  const flags = {
    'no-source-context',
    'no-rewrite-paths',
    'no-js-source-map',
    'dry-run'
  };
  const options = {
    'dsn',
    'upload-token',
    'upload-token-file',
    'api-key',
    'api-key-file',
    'project-id',
    'release',
    'package-root',
    'debug-id',
    'timeout-secs',
    'poll-interval-ms'
  };
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--help' || arg == '-h') return uploadHelp;
    if (arg.startsWith('--')) {
      final parts = arg.substring(2).split('=');
      final name = parts.first;
      if (flags.contains(name) && parts.length == 1) {
        switches.add(name);
        continue;
      }
      if (!options.contains(name))
        throw FormatException('unknown option --$name');
      if (parts.length > 1) {
        values[name] = parts.skip(1).join('=');
      } else {
        if (++i >= args.length || args[i].startsWith('--'))
          throw FormatException('--$name requires a value');
        values[name] = args[i];
      }
    } else {
      if (arg.startsWith('-') || build != null)
        throw const FormatException('expected one BUILD_DIR; use --help');
      build = arg;
    }
  }
  String? option(String name) {
    final suffix = name.replaceAll('-', '_').toUpperCase();
    final current = env['TRACEBRO_$suffix'];
    final fallback = env['WASMWATCH_$suffix'];
    return values[name] ?? (current != null && current.isNotEmpty ? current : fallback);
  }
  int duration(String name, int fallback) {
    final n = int.tryParse(values[name] ?? '$fallback');
    if (n == null || n < 0)
      throw FormatException('--$name must be a non-negative integer');
    return n;
  }

  final timeout = duration('timeout-secs', 300);
  final interval = duration('poll-interval-ms', 250);
  var token = option('upload-token');
  if (values['upload-token-file'] != null) {
    if (token != null)
      throw const FormatException(
          '--upload-token-file conflicts with --upload-token/TRACEBRO_UPLOAD_TOKEN');
    try {
      token = File(values['upload-token-file']!)
          .readAsStringSync()
          .replaceFirst(RegExp(r'[\r\n]+$'), '');
    } catch (_) {
      throw const FormatException('could not read upload token file');
    }
  }
  var key = option('api-key');
  if (values['api-key-file'] != null) {
    if (key != null)
      throw const FormatException(
          '--api-key-file conflicts with --api-key/TRACEBRO_API_KEY');
    try {
      key = File(values['api-key-file']!)
          .readAsStringSync()
          .replaceFirst(RegExp(r'[\r\n]+$'), '');
    } catch (_) {
      throw const FormatException('could not read API key file');
    }
  }
  // Precedence: upload token, then the deprecated API key; null means the DSN key fallback.
  final bearer = token ?? key;
  final dir = Directory(build ?? 'build/web').absolute;
  for (final name in ['main.dart.wasm', 'main.dart.wasm.map', 'index.html']) {
    if (!File('${dir.path}/$name').existsSync())
      throw FormatException(
          'missing ${dir.path}/$name; run flutter build web --wasm --source-maps --no-strip-wasm');
  }
  final dsn = option('dsn');
  if (!switches.contains('dry-run') && dsn == null)
    throw const FormatException('provide --dsn or TRACEBRO_DSN');
  final mapFile = File('${dir.path}/main.dart.wasm.map');
  final root = findRoot(mapFile, values['package-root']);
  final version = pubspecField(root, 'version');
  final release = option('release') ??
      (version == null || version.isEmpty
          ? throw const FormatException(
              'pubspec has no version; pass --release')
          : '${pubspecField(root, 'name')}@$version');
  final map = jsonDecode(mapFile.readAsStringSync()) as Map<String, dynamic>;
  final wasm = File('${dir.path}/main.dart.wasm').readAsBytesSync();
  deriveIdentity(wasm, map);
  if (!switches.contains('no-source-context')) enrichSources(map, root);
  if (!switches.contains('no-rewrite-paths')) rewriteSources(map, root);
  final identity = deriveIdentity(wasm, map);
  final id = identity['debug_id'] as String;
  if (values['debug-id'] != null && values['debug-id'] != id)
    throw FormatException(
        'explicit debug ID does not match artifact-derived ID $id');
  map.remove('x_wasmwatch_artifact');
  map['x_tracebro_artifact'] = identity;
  final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(map));
  atomicWrite(mapFile, bytes);
  injectGlobals(File('${dir.path}/index.html'), id, release);
  final jsFile = File('${dir.path}/main.dart.js.map');
  final jsFound = !switches.contains('no-js-source-map') && jsFile.existsSync();
  var jsLine = switches.contains('no-js-source-map')
      ? '\njs source map skipped (--no-js-source-map)'
      : jsFound
          ? ''
          : '\njs source map not found (main.dart.js.map)';
  String artifact;
  if (switches.contains('dry-run')) {
    if (jsFound) jsLine = '\njs source map found (dry run, not uploaded)';
    artifact = 'dry-run (no network upload)';
  } else {
    final target = UploadTarget.resolve(dsn!, bearer, option('project-id'));
    artifact = await uploadArtifact(
        target, 'wasm_source_map', id, release, bytes, timeout, interval);
    if (jsFound) {
      // Uploaded from an in-memory copy: the file on disk may be deployed as-is.
      // Any JS map failure is a warning: the WASM map is already uploaded, so it must never fail the build.
      try {
        final jsBytes = _jsMapBytes(jsFile, root,
            rewrite: !switches.contains('no-rewrite-paths'), context: !switches.contains('no-source-context'));
        jsLine =
            '\njs artifact ${await uploadArtifact(target, 'js_source_map', id, release, jsBytes, timeout, interval)}';
      } on UploadApiRejected catch (e) {
        if (e.status == 400 && e.code == 'invalid_artifact_type') {
          stderr.writeln(
              'Tracebro: warning: server does not accept JS source maps yet; skipped main.dart.js.map');
          jsLine = '\njs source map skipped (not supported by the server)';
        } else {
          stderr.writeln(
              'Tracebro: warning: JS source map upload failed; skipped main.dart.js.map: ${e.code}');
          jsLine = '\njs source map skipped (upload failed)';
        }
      } catch (e) {
        stderr.writeln(
            'Tracebro: warning: JS source map upload failed; skipped main.dart.js.map: $e');
        jsLine = '\njs source map skipped (upload failed)';
      }
    }
  }
  final total = (map['sources'] as List).length;
  final context = (map['sourcesContent'] as List? ?? [])
      .take(total)
      .where((v) => v != null)
      .length;
  return 'debug id $id\nrelease $release\nsources with context $context/$total\nartifact $artifact$jsLine';
}

/// Source paths are rewritten like the Wasm map's; anything that cannot be handled is uploaded unmodified.
List<int> _jsMapBytes(File file, Directory root, {required bool rewrite, bool context = true}) {
  final original = file.readAsBytesSync();
  if (!rewrite && !context) return original;
  try {
    final map = jsonDecode(utf8.decode(original)) as Map<String, dynamic>;
    if (context) enrichSources(map, root);
    if (rewrite) rewriteSources(map, root);
    return utf8.encode(jsonEncode(map));
  } catch (_) {
    return original;
  }
}
