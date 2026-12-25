import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';

/// A `library`, `import`, `export` or `part` directive, read without the
/// analyzer: files are read before the analysis server starts and after it
/// stops.
final class Directive {
  Directive._({
    required this.keyword,
    required this.body,
    required this.isAnnotated,
    required this.start,
    required this.end,
  });

  /// The directives of the file with [content]. Offsets index [content].
  static Iterable<Directive> allIn(String content) sync* {
    final from = content.startsWith('#!')
        ? content.indexOfOrNull('\n') ?? content.length
        : 0;
    for (
      var directive = _directiveAt(content, from);
      directive != null;
      directive = _directiveAt(content, directive.end)
    ) {
      yield directive;
    }
  }

  /// The `import` that a `@docImport` stands for, or `null` when it names no
  /// file. [text] is what follows `@docImport` on its line, which may lack the
  /// `;`. Offsets index [text].
  static Directive? ofDocImport(String text) {
    if (stringLiteralEnd(text, 0) == null) {
      return null;
    }
    final end = _statementEnd(text, 0);
    return ._(
      keyword: 'import',
      body: stripComments(text.substring(0, end?.let((end) => end - 1))),
      isAnnotated: false,
      start: 0,
      end: end ?? text.length,
    );
  }

  /// The `import` directives of the file with [content].
  static Iterable<Directive> importsIn(String content) =>
      allIn(content).where((directive) => directive.isImport);

  /// `library`, `import`, `export` or `part`.
  final String keyword;

  /// Everything between the keyword and the `;`, with comments blanked.
  final String body;

  /// Whether annotations, which a tool may read, come before [start].
  final bool isAnnotated;

  /// Where the keyword starts.
  final int start;

  final int end;

  bool get isImport => keyword == 'import';

  bool get isPartOf => keyword == 'part' && _partOf.hasMatch(body);

  /// Whether the file that holds it is needed even when it has no
  /// declarations: other files use code through an `export` or a `part`, and a
  /// code generator may read annotations such as `@GenerateMocks([A])`.
  bool get keepsFile =>
      isAnnotated || keyword == 'export' || (keyword == 'part' && !isPartOf);

  /// Whether it is an `import … deferred as …`, whose prefix has uses that name
  /// no declaration, such as `prefix.loadLibrary()`.
  bool get isDeferred => isImport && _deferred.hasMatch(body);

  /// Whether it has an `if (…)` clause.
  bool get isConditional => _condition.hasMatch(body);

  /// The URIs it names, the default one first. Strings compared in its
  /// conditions are not URIs.
  List<RegExpMatch> get uris {
    final conditions = _condition.allMatches(body).toList();
    return uriLiteral
        .allMatches(body)
        .where(
          (uri) =>
              conditions.none((c) => c.start <= uri.start && uri.end <= c.end),
        )
        .toList();
  }

  /// The files it names, written in [from], as absolute paths. URIs of other
  /// schemes and unknown packages are left out.
  List<String> pathsFrom(String from, PackageResolver packages) => [
    for (final uri in uris)
      if (packages.resolve(uri.namedGroup('uri')!, from)
          case final path? && != unknownPackage)
        path,
  ];
}

/// The library that the file at [path] belongs to: the file that its
/// `part of` directive names, through parts of parts, or [path] itself.
/// `null` when a directive names a library by its name, not its file, or when
/// the `part of` directives form a cycle, which doesn't compile.
String? libraryOf(String path, PackageResolver packages) {
  final seen = <String>{};
  for (String? file = path; file != null && seen.add(file);) {
    final partOf = _partDirectivesIn(
      file,
    ).firstWhereOrNull((directive) => directive.isPartOf);
    if (partOf == null) {
      return file;
    }
    file = partOf.pathsFrom(file, packages).firstOrNull;
  }
  return null;
}

/// The files of [library]: itself and its parts, through parts of parts.
Set<String> filesOfLibrary(String library, PackageResolver packages) =>
    reachableFrom(
      [library],
      (path) => [
        for (final directive in _partDirectivesIn(path))
          if (!directive.isPartOf) ...directive.pathsFrom(path, packages),
      ],
    );

/// The `part` and `part of` directives of the file at [path].
Iterable<Directive> _partDirectivesIn(String path) =>
    Directive.allIn(readSource(path) ?? '').where((d) => d.keyword == 'part');

/// Whether [content] has nothing but comments and `library`, `import` or
/// `part of` directives without annotations. Any other directive counts as
/// content. Reads only up to the first other token.
bool isDirectiveOnly(String content) {
  final directives = Directive.allIn(content).toList();
  final end = directives.lastOrNull?.end ?? 0;
  return directives.none((directive) => directive.keepsFile) &&
      skipCommentsAndWhitespace(content, end) == content.length;
}

/// The first directive at or after [from], or `null` when another token comes
/// first: directives stand before all other code.
Directive? _directiveAt(String content, int from) {
  final first = skipCommentsAndWhitespace(content, from);
  var start = first;
  while (content.startsWith('@', start)) {
    final end = _annotationEnd(content, start);
    if (end == null) {
      return null;
    }
    start = skipCommentsAndWhitespace(content, end);
  }
  final keyword = _wordAt(content, start);
  final bodyStart = skipCommentsAndWhitespace(content, start + keyword.length);
  final namesFile =
      bodyStart < content.length &&
      stringLiteralEnd(content, bodyStart) != null;
  final isDirective = switch (keyword) {
    'library' => true,
    'import' || 'export' => namesFile,
    'part' => namesFile || _wordAt(content, bodyStart) == 'of',
    _ => false,
  };
  if (!isDirective) {
    return null;
  }
  return _statementEnd(content, bodyStart)?.let(
    (end) => ._(
      keyword: keyword,
      body: stripComments(content.substring(bodyStart, end - 1)),
      isAnnotated: start != first,
      start: start,
      end: end,
    ),
  );
}

/// The index just past the annotation at [from], such as `@A<int>.b(1)`, or
/// `null` when a bracket in it isn't closed.
int? _annotationEnd(String content, int from) {
  int? end = _wordEnd(content, from + 1);
  while (end != null) {
    final next = skipCommentsAndWhitespace(content, end);
    if (content.startsWith('.', next)) {
      end = _wordEnd(content, next + 1);
    } else if (content.startsWith('<', next) || content.startsWith('(', next)) {
      end = bracketsEnd(content, next);
    } else {
      return end;
    }
  }
  return null;
}

/// The index just past the first identifier at or after [from], with only
/// comments and whitespace before it.
int _wordEnd(String content, int from) {
  final start = skipCommentsAndWhitespace(content, from);
  return start + _wordAt(content, start).length;
}

/// The index just past the bracket that closes the one at [from], or `null`
/// when there is none.
int? bracketsEnd(String content, int from) {
  final open = content[from];
  for (
    var i = skipCommentsAndWhitespace(content, from + 1);
    i < content.length;
  ) {
    final char = content[i];
    if (char == _closing[open]) {
      return i + 1;
    }
    // In `(a < b)`, `<` opens nothing.
    final isOpening =
        _closing.containsKey(char) && (char != '<' || open == '<');
    final end = isOpening
        ? bracketsEnd(content, i)
        : stringLiteralEnd(content, i) ?? i + 1;
    if (end == null) {
      return null;
    }
    i = skipCommentsAndWhitespace(content, end);
  }
  return null;
}

const _closing = {'(': ')', '[': ']', '{': '}', '<': '>'};

/// The index just past the first `;` at or after [from] outside comments and
/// strings, or `null` when there is none.
int? _statementEnd(String content, int from) {
  for (var i = skipCommentsAndWhitespace(content, from); i < content.length;) {
    if (content[i] == ';') {
      return i + 1;
    }
    i = skipCommentsAndWhitespace(
      content,
      stringLiteralEnd(content, i) ?? i + 1,
    );
  }
  return null;
}

/// The identifier at [from], or `''` when none starts there.
String _wordAt(String content, int from) =>
    _identifier.matchAsPrefix(content, from)?.group(0) ?? '';

final _identifier = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

final _partOf = RegExp(r'^of\b');

final _deferred = RegExp(r'\bdeferred\s+as\b');

/// The parenthesized condition of an `if` clause.
final _condition = RegExp(r'\bif\s*\([^)]*\)');
