/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// Directory names that never contain source worth analyzing.
const _skippedDirs = {
  '.dart_tool',
  '.git',
  'build',
  '.fvm',
  'node_modules',
  '.widget_preview',
};

/// Filename suffixes produced by common Dart/Flutter code generators.
const _generatedSuffixes = [
  '.g.dart',
  '.freezed.dart',
  '.gr.dart',
  '.config.dart',
  '.mocks.dart',
  '.gen.dart',
  '.pb.dart',
  '.pbenum.dart',
  '.pbjson.dart',
  '.pbserver.dart',
  '.chopper.dart',
];

/// The `.dart` files discovered under the configured root, split by role.
typedef DiscoveredDartFiles = ({
  /// Files whose declarations are scanned and reported as candidates.
  List<String> candidates,

  /// Files that aren't scanned but still opened, so that a declaration used
  /// only in them isn't reported as unused: generated files, unless they are
  /// [candidates], and the files of [ignored] and [inDotDirs].
  List<String> warmOnly,

  /// The files of [warmOnly] that a `// ciach:ignore-file` marker put there.
  List<String> ignored,

  /// The files of [warmOnly] below a directory whose name starts with a dot,
  /// such as `.github`. Like `dart analyze`, ciach reports nothing in such a
  /// directory unless an include glob names it, but the uses in it count.
  List<String> inDotDirs,
});

/// Discovers the `.dart` files under the configured root that should be
/// scanned for declarations, honoring include/exclude globs and
/// generated-file rules. The excluded generated files are returned as
/// `warmOnly` (see [DiscoveredDartFiles]) so the caller can open them for
/// reference resolution.
///
/// Results are returned as absolute file paths, sorted for stable output.
///
/// The include/exclude globs deliberately don't filter the generated files: a
/// reference can live in a generated file the user isn't scanning. An exclude
/// glob leaves out files in directories such as `.github` altogether. Skipped
/// directories (`build/`, `.dart_tool/`, …) are left out of both.
DiscoveredDartFiles discoverDartFilesSplit(FinderOptions options) {
  // Already absolute and normalized: `FinderOptions` is the only way in.
  final rootPath = options.rootPath;
  final context = p.Context(style: .posix);
  final scannedDirectory = escapeGlob(
    relativePosix(rootPath, options.globRootPath),
  );

  final includeGlobs = _globs(options.includeGlobs, context);
  final dotIncludeGlobs = _globs(
    options.includeGlobs.where((glob) => _namesDotDir(glob, scannedDirectory)),
    context,
  );
  final excludeGlobs = _globs(options.excludeGlobs, context);
  final generatedGlobs = _globs(options.additionalGeneratedGlobs, context);

  final candidates = <String>[];
  final warmOnly = <String>[];
  final ignored = <String>[];
  final dartFiles = filesUnder(
    .new(rootPath),
  ).where((path) => path.endsWith('.dart'));
  for (final path in dartFiles) {
    // In POSIX form so globs behave predictably.
    final relative = relativePosix(path, options.globRootPath);
    if (isInDotDir(relativePosix(path, rootPath)) &&
        !_matchesAny(dotIncludeGlobs, relative)) {
      if (!_matchesAny(excludeGlobs, relative)) {
        warmOnly.add(path);
      }
      continue;
    }
    // Read once, and only when a check needs it.
    late final source = _read(.new(path));
    if (!options.includeGenerated &&
        (_matchesAny(generatedGlobs, relative) ||
            _isGenerated(relative, () => source))) {
      warmOnly.add(path);
      continue;
    }
    if (!_isSelected(relative, includeGlobs, excludeGlobs)) {
      continue;
    }
    if (IgnoreMarkers.parse(source).ignoresFile) {
      warmOnly.add(path);
      ignored.add(path);
      continue;
    }

    candidates.add(path);
  }

  candidates.sort();
  warmOnly.sort();
  ignored.sort();
  return (
    candidates: candidates,
    warmOnly: warmOnly,
    ignored: ignored,
    inDotDirs: warmOnly
        .where((path) => isInDotDir(relativePosix(path, rootPath)))
        .toList(),
  );
}

/// Whether [relative] matches an [include] glob, when there are any, and no
/// [exclude] glob.
bool _isSelected(String relative, List<Glob> include, List<Glob> exclude) =>
    (include.isEmpty || _matchesAny(include, relative)) &&
    !_matchesAny(exclude, relative);

bool _matchesAny(List<Glob> globs, String relative) =>
    globs.any((glob) => glob.matches(relative));

List<Glob> _globs(Iterable<String> patterns, p.Context context) => [
  for (final pattern in patterns) .new(pattern, context: context),
];

/// Whether the file at [relativePath] is in a directory whose name starts with
/// a dot.
bool isInDotDir(String relativePath) =>
    p.posix.split(p.posix.dirname(relativePath)).any(_isDotDir);

/// Matches a glob that names a directory with a dot, such as `.github/**` or
/// `{lib,.github}/**`. `**` alone matches such directories too, but doesn't ask
/// for them.
final _dotDirPattern = RegExp(r'(?:^|/)(?:\{(?:[^{}]*,)?)?\.(?!\.?(?:/|$))');

/// Whether [glob] names a directory with a dot below [scannedDirectory], which
/// is escaped as a glob. A dot in the path of [scannedDirectory] doesn't count,
/// because `**` in a scan of `.github` is held as `.github/**`.
bool _namesDotDir(String glob, String scannedDirectory) =>
    _dotDirPattern.hasMatch(
      glob.startsWith('$scannedDirectory/')
          ? glob.substring(scannedDirectory.length + 1)
          : glob,
    );

/// Returns whether an exclude glob of [options] matches the file at a path.
bool Function(String path) excludedBy(FinderOptions options) {
  final globs = _globs(options.excludeGlobs, .new(style: .posix));
  return (path) =>
      _matchesAny(globs, relativePosix(path, options.globRootPath));
}

bool _isDotDir(String name) => name.startsWith('.') && name != '.';

/// Whether the file at [relativePath] is generated: by its name, or by the
/// banner atop its [source].
bool _isGenerated(String relativePath, String Function() source) {
  final name = p.basename(relativePath);
  if (_generatedSuffixes.any(name.endsWith)) {
    return true;
  }
  final content = source();
  return isGeneratedBanner(content.substring(0, min(content.length, 2000)));
}

/// The banner that build_runner writes at the top of a generated file. It is
/// matched anywhere in the first 300 characters of the file.
const _buildBanner = 'GENERATED CODE - DO NOT MODIFY BY HAND';

/// A banner that warns against editing generated code, or `flutterfire
/// configure`'s, which doesn't.
final _banner = RegExp(
  r'\b(?:auto-?)?generated\b.{0,200}?\b(?:do not|don.t|must not)\s+(?:\w+\s+)?(?:edit|modify)\b|\b(?:do not|don.t)\s+(?:edit|modify)\b.{0,200}?\bgenerated\b|\bgenerated by flutterfire cli\b',
  caseSensitive: false,
);

/// Returns whether [source] starts with a banner that marks generated code.
/// Only the comments before the first declaration are read. Doc comments are
/// skipped, because a doc comment can mention generated code in a file that
/// is not generated.
bool isGeneratedBanner(String source) {
  if (source.substring(0, min(source.length, 300)).contains(_buildBanner)) {
    return true;
  }
  final comments = StringBuffer();
  var inBlock = false;
  for (final raw in const LineSplitter().convert(source)) {
    final line = raw.trim();
    if (inBlock) {
      comments.write(' $line');
      inBlock = !line.contains('*/');
    } else if (line.startsWith('///')) {
      continue;
    } else if (line.startsWith('//')) {
      comments.write(' $line');
    } else if (line.startsWith('/*')) {
      comments.write(' $line');
      inBlock = !line.substring(2).contains('*/');
    } else if (line.isNotEmpty) {
      break;
    }
  }
  return _banner.hasMatch(comments.toString());
}

/// The text of [file]; empty when it cannot be read.
String _read(File file) {
  try {
    return file.readAsStringSync();
  } on FileSystemException {
    return '';
  }
}

/// Every file under [dir], never entering a skipped directory. Below a
/// directory whose name starts with a dot, it also skips git worktrees, which
/// are copies of the repository. Paths are absolute and normalized.
///
/// {@template ciach.on_unlistable}
/// Throws a [FileSystemException] at a directory that can't be listed, such as
/// one of another user. If [onUnlistable] is given, passes the exception to it
/// instead and leaves the directory out.
/// {@endtemplate}
Iterable<String> filesUnder(
  Directory dir, {
  void Function(FileSystemException)? onUnlistable,
}) => _filesUnder(dir, onUnlistable, inDotDir: false);

Iterable<String> _filesUnder(
  Directory dir,
  void Function(FileSystemException)? onUnlistable, {
  required bool inDotDir,
}) sync* {
  final List<FileSystemEntity> entries;
  try {
    entries = dir.listSync(followLinks: false);
  } on FileSystemException catch (e) {
    if (onUnlistable == null) {
      rethrow;
    }
    onUnlistable(e);
    return;
  }
  for (final entity in entries) {
    switch (entity) {
      case File():
        yield p.normalize(entity.absolute.path);
      case Directory():
        final name = p.basename(entity.path);
        final belowDotDir = inDotDir || _isDotDir(name);
        if (!_skippedDirs.contains(name) &&
            !(belowDotDir && _isWorktree(entity))) {
          yield* _filesUnder(entity, onUnlistable, inDotDir: belowDotDir);
        }
    }
  }
}

/// Whether [dir] is a git worktree. A submodule also has a `.git` file, but one
/// that names a directory in `.git/modules/`.
bool _isWorktree(Directory dir) =>
    _worktreeGitFile.hasMatch(_read(.new(p.join(dir.path, '.git'))));

final _worktreeGitFile = RegExp(
  r'^gitdir: (?!.*\.git/modules/).*/worktrees/[^/]+$',
  multiLine: true,
);
