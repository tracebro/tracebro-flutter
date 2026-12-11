import 'dart:io';
import 'package:tracebro/src/cli/upload_sourcemaps.dart';

Future<void> main(List<String> arguments) async {
  try {
    stdout.writeln(await runUploadSourcemaps(arguments));
  } catch (error) {
    stderr.writeln('Tracebro: $error');
    exitCode = 1;
  }
}
