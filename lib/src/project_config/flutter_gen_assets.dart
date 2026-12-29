/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:path/path.dart' as p;

/// Returns the files among [dartFiles], the Dart files of the package in
/// [packagePath], that FlutterGen generated for the assets of the package, as
/// POSIX paths that are relative to [packagePath].
///
/// pubspec.yaml or build.yaml can set the directory, but the name is always
/// the same, and the banner of the file names FlutterGen.
List<String> flutterGenAssetFiles(String packagePath, List<String> dartFiles) =>
    [
      for (final path in dartFiles)
        if (p.basename(path) == 'assets.gen.dart' &&
            (readSource(path)?.contains('FlutterGen') ?? false))
          relativePosix(path, packagePath),
    ];
