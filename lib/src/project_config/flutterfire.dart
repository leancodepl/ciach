import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/util/files.dart';
import 'package:path/path.dart' as p;

/// Returns globs for the Dart files `flutterfire configure` wrote, as the
/// `firebase.json` in [packagePath] records them. Their names are whatever
/// `--out` said, `lib/firebase_options.dart` by default.
Iterable<String> flutterFireGeneratedGlobs(String packagePath) sync* {
  if (readJson(p.join(packagePath, 'firebase.json')) case {
    'flutter': {'platforms': {'dart': final Map<String, Object?> outputs}},
  }) {
    for (final output in outputs.keys) {
      yield escapeGlob(p.posix.normalize(output));
    }
  }
}
