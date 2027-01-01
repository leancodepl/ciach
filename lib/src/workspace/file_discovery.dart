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
import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/parsers.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:petitparser/petitparser.dart';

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
  final scannedDirectory = escapeGlob(
    relativePosix(rootPath, options.globRootPath),
  );

  final includeGlobs = _globs(options.includeGlobs);
  final dotIncludeGlobs = _globs(
    options.includeGlobs.where((glob) => _namesDotDir(glob, scannedDirectory)),
  );
  final excludeGlobs = _globs(options.excludeGlobs);
  final isLeftOut = _leftOutAsGenerated(options);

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
    late final source = readSource(path) ?? '';
    if (isLeftOut(relative, () => source)) {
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

List<Glob> _globs(Iterable<String> patterns) => [
  for (final pattern in patterns) .new(pattern, context: p.posix),
];

/// Whether the file at [relativePath] is in a directory whose name starts with
/// a dot.
bool isInDotDir(String relativePath) =>
    p.posix.split(p.posix.dirname(relativePath)).any(_isDotDir);

/// A `/` and the name of a directory with a dot in a glob, such as `/.github` or
/// `/{lib,.github`. `**` alone matches such directories too, but doesn't ask for
/// them.
final _dotDirInGlob = _dotDirParser().toPattern();

Parser<void> _dotDirParser() {
  final slashOrEnd = [char('/'), endOfInput()].toChoiceParser();
  final Parser<void> dotName =
      char('.') & (char('.').optional() & slashOrEnd).not();
  final alternative = pattern('^{},').star() & char(',');
  return char('/') &
      [
        dotName,
        char('{') & alternative.starLazy(dotName) & dotName,
      ].toChoiceParser();
}

/// Whether [glob] names a directory with a dot below [scannedDirectory], which
/// is escaped as a glob. A dot in the path of [scannedDirectory] doesn't count,
/// because `**` in a scan of `.github` is held as `.github/**`.
bool _namesDotDir(String glob, String scannedDirectory) {
  final below = glob.startsWith('$scannedDirectory/')
      ? glob.substring(scannedDirectory.length)
      : '/$glob';
  return below.contains(_dotDirInGlob);
}

/// Returns whether an exclude glob of [options] matches the file at a path.
bool Function(String path) excludedBy(FinderOptions options) {
  final globs = _globs(options.excludeGlobs);
  return (path) =>
      _matchesAny(globs, relativePosix(path, options.globRootPath));
}

bool _isDotDir(String name) => name.startsWith('.') && name != '.';

/// Returns whether a scan with [options] leaves out the file at a path, whose
/// source the second argument reads, because it is generated.
bool Function(String relativePath, String Function() source)
_leftOutAsGenerated(FinderOptions options) {
  if (options.includeGenerated) {
    return (_, _) => false;
  }
  final globs = _globs(options.additionalGeneratedGlobs);
  final scanned = _scannedGeneratedFiles(options);
  return (relativePath, source) =>
      _matchesAny(globs, relativePath) ||
      !scanned.contains(relativePath) && _isGenerated(relativePath, source);
}

/// Returns the generated files that are scanned, because what they declare comes
/// from a file that people write, such as an ARB file.
Set<String> _scannedGeneratedFiles(FinderOptions options) => {
  for (final translations in options.translations) translations.dartFile,
};

/// Whether the file at [relativePath] is generated: by its name, or by the
/// banner atop its [source].
bool _isGenerated(String relativePath, String Function() source) {
  final name = p.basename(relativePath);
  if (_generatedSuffixes.any(name.endsWith)) {
    return true;
  }
  return isGeneratedBanner(source());
}

/// The banner that build_runner writes at the top of a generated file. It is
/// matched anywhere in the first 300 characters of the file.
const _buildBanner = 'GENERATED CODE - DO NOT MODIFY BY HAND';

/// A banner that warns against editing generated code, or `flutterfire
/// configure`'s, which doesn't.
final _banner = _bannerParser();

Parser<void> _bannerParser() {
  Parser<void> words(String text) =>
      string(text, ignoreCase: true) & word().not();
  // Up to 200 characters, so that both parts are about the same thing.
  Parser<void> near(Parser<void> first, Parser<void> second) {
    final next = word().neg() & second;
    return first & any().repeatLazy(next, 0, 199) & next;
  }

  final generated =
      (string('auto', ignoreCase: true) & char('-').optional()).optional() &
      words('generated');
  final doNot = [
    words('do not'),
    // Any apostrophe, such as `'` or `’`.
    string('don', ignoreCase: true) & any() & words('t'),
  ].toChoiceParser();
  final edit = [words('edit'), words('modify')].toChoiceParser();
  final space = whitespace().plus();
  final banner = [
    near(
      generated,
      [doNot, words('must not')].toChoiceParser() &
          space &
          <Parser<void>>[edit, word().plus() & space & edit].toChoiceParser(),
    ),
    near(doNot & space & edit, words('generated')),
    words('generated by flutterfire cli'),
  ].toChoiceParser();
  // A whole word at a time, so that `ungenerated` doesn't match.
  return [word().plus(), any()].toChoiceParser().starLazy(banner) & banner;
}

/// Returns whether [source] starts with a banner that marks generated code.
/// Only the comments before the first declaration are read. Doc comments are
/// skipped, because a doc comment can mention generated code in a file that
/// is not generated.
bool isGeneratedBanner(String source) {
  if (source.substring(0, min(source.length, 300)).contains(_buildBanner)) {
    return true;
  }
  // On one line, because the text of a banner can continue on the next one.
  final text = [
    for (final comment in DartTokens.beforeBrace(source).headerComments)
      if (!comment.text.startsWith('///'))
        for (final line in const LineSplitter().convert(comment.text))
          line.trim(),
  ].join(' ');
  return _banner.accept(text);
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
    _gitDir
        .valueIn(readSource(p.join(dir.path, '.git')) ?? '')
        ?.let(
          (gitDir) =>
              !gitDir.contains('.git/modules/') &&
              p.posix.basename(p.posix.dirname(gitDir)) == 'worktrees',
        ) ??
    false;

/// The path in a `.git` file.
final _gitDir = pattern('^\r\n').plusString().skip(before: string('gitdir: '));
