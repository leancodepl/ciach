/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:petitparser/petitparser.dart';

extension AbsolutePath on String {
  /// This path made absolute and normalized.
  String get absoluteNormalized => p.normalize(p.absolute(this));
}

/// [absPath] expressed relative to [rootPath], with `/` separators — the form
/// used for a finding's and a coupled removal's `filePath`.
String relativePosix(String absPath, String rootPath) =>
    p.split(p.relative(absPath, from: rootPath)).join('/');

/// The absolute, normalized path of [posixPath], a root-relative `/`-path such
/// as a finding's `filePath`, under [rootPath]. The inverse of [relativePosix].
String absoluteUnder(String posixPath, String rootPath) =>
    p.joinAll([rootPath, ...p.posix.split(posixPath)]).absoluteNormalized;

/// A usage site's path for display: relative to [rootPath] inside the scanned
/// package, to [analysisRoot] outside it — `pkgs/app/lib/x.dart`, not
/// `../app/lib/x.dart`.
String relativeUsagePosix(
  String absPath,
  String rootPath,
  String analysisRoot,
) => p.isWithin(rootPath, absPath)
    ? relativePosix(absPath, rootPath)
    : relativePosix(absPath, analysisRoot);

/// Whether [analysisRoot] contains [rootPath] — the invariant a widened
/// analysis root has to meet. Both must be absolute and normalized.
bool analysisRootContains(String analysisRoot, String rootPath) =>
    p.equals(analysisRoot, rootPath) || p.isWithin(analysisRoot, rootPath);

/// The nearest directory that is or contains each of [dirs], absolute and
/// normalized.
String commonAncestor(List<String> dirs) => dirs.reduce(
  (common, dir) => selfAndAncestors(
    common,
  ).firstWhere((ancestor) => analysisRootContains(ancestor, dir)),
);

/// [dir] and every directory above it, the nearest first.
Iterable<String> selfAndAncestors(String dir) sync* {
  yield dir;
  if (p.dirname(dir) case final parent when parent != dir) {
    yield* selfAndAncestors(parent);
  }
}

/// Splits [path] at the first dot of its file name: `lib/strings.gen.dart` into
/// the stem `lib/strings` and the extensions `.gen.dart`.
({String stem, String extensions}) splitExtensions(String path) {
  final name = p.basename(path);
  final extensions = name.substring(name.indexOfOrNull('.') ?? name.length);
  final stem = path.substring(0, path.length - extensions.length);
  return (stem: stem, extensions: extensions);
}

/// Returns a glob that matches only the path [literal].
String escapeGlob(String literal) =>
    literal.replaceAllMapped(_globSyntax, (m) => '\\${m[0]}');

final _globSyntax = anyOf(r'*?[]{},\').toPattern();
