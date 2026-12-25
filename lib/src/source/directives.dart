import 'package:ciach/src/source/dart_tokens.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';

/// A `library`, `import`, `export`, `part` or `part of` directive.
extension type Directive._(DeclarationTokens _declaration) {
  /// The directives of the file with [content]. Offsets index [content].
  static Iterable<Directive> allIn(String content) => amongTokens(.of(content));

  /// The directives at the start of [tokens].
  static Iterable<Directive> amongTokens(DartTokens tokens) =>
      DeclarationTokens.from(
        tokens.all.firstOrNull,
      ).map(Directive._).takeWhile((directive) => directive._isDirective);

  /// The `import` directives of the file with [content].
  static Iterable<Directive> importsIn(String content) =>
      allIn(content).where((directive) => directive.isImport);

  Token get _keyword => afterMetadata(_declaration.range.first);

  Iterable<Token> get _tokens =>
      TokenRange(_keyword, _declaration.range.last).tokens;

  /// Whether this is one, unlike a declaration such as `part() {}`.
  bool get _isDirective => switch (_keyword.lexeme) {
    'import' || 'export' => _keyword.next?.kind == .string,
    'part' => _keyword.next?.kind == .string || isPartOf,
    'library' =>
      (_keyword.next?.isWord ?? false) || _keyword.next?.lexeme == ';',
    _ => false,
  };

  /// Whether a `;` ends it.
  bool get _isComplete => _declaration.range.last.lexeme == ';';

  bool get isImport => _keyword.lexeme == 'import';

  bool get isExport => _keyword.lexeme == 'export';

  bool get isPart => _keyword.lexeme == 'part' && !isPartOf;

  bool get isPartOf =>
      _keyword.lexeme == 'part' && _keyword.next?.lexeme == 'of';

  /// Whether annotations, which a tool may read, come before [start].
  bool get isAnnotated => _keyword != _declaration.range.first;

  /// Where the keyword starts.
  int get start => _keyword.offset;

  int get end => _declaration.range.last.end;

  /// Whether the file that holds it is needed even when it has no
  /// declarations: other files use code through an `export` or a `part`, and a
  /// code generator may read annotations such as `@GenerateMocks([A])`.
  bool get keepsFile => isAnnotated || isExport || isPart;

  /// Whether it is an `import … deferred as …`, whose prefix has uses that name
  /// no declaration, such as `prefix.loadLibrary()`.
  bool get isDeferred => _keywords.any((token) => token.lexeme == 'deferred');

  /// Whether it has an `if (…)` clause.
  bool get isConditional => _keywords.any((token) => token.lexeme == 'if');

  /// The URIs it names, the default one first.
  List<String> get uris => [
    for (final part in _tokens)
      // Adjacent strings are one URI, and a condition can compare with a
      // string in its brackets.
      if (part.kind == .string && part.previous?.kind != .string)
        ?_uriFrom(part),
  ];

  static String? _uriFrom(Token first) {
    final parts = [
      for (final part in first.siblings.takeWhile((t) => t.kind == .string))
        part.stringValue,
    ];
    return parts.contains(null) ? null : parts.join();
  }

  /// The names that its `show` clauses let through, or `null` when it has
  /// none.
  Set<String>? get shown => _namesAfter(
    'show',
  ).fold(null, (shown, names) => shown?.intersection(names) ?? names);

  /// The names that its `hide` clauses leave out.
  Set<String> get hidden => {..._namesAfter('hide').flattened};

  /// The words after its URIs, without the prefix.
  Iterable<Token> get _keywords =>
      _tokens.where((token) => token.isWord && token.previous?.lexeme != 'as');

  /// The names in each clause that starts with [keyword].
  Iterable<Set<String>> _namesAfter(String keyword) => [
    for (final token in _keywords)
      if (token.lexeme == keyword && token.previous?.lexeme != ',')
        {for (final name in splitAtCommas(token.next)) name.first.lexeme},
  ];

  /// The files it names, written in [from], as absolute paths. URIs of other
  /// schemes and unknown packages are left out.
  List<String> pathsFrom(String from, PackageResolver packages) => [
    for (final uri in uris)
      if (packages.resolve(uri, from) case final path? && != unknownPackage)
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
    final partOf = _directivesOf(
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
        for (final directive in _directivesOf(path))
          if (directive.isPart) ...directive.pathsFrom(path, packages),
      ],
    );

/// The directives of the file at [path].
Iterable<Directive> _directivesOf(String path) =>
    readSource(path)?.let(Directive.allIn) ?? const [];

/// Whether [content] has nothing but comments and `library`, `import` or
/// `part of` directives without annotations. Any other directive counts as
/// content, and so that no code is lost, a syntax error does too.
bool isDirectiveOnly(String content) {
  final tokens = DartTokens.of(content);
  final directives = Directive.amongTokens(tokens).toList();
  return tokens.isBalanced &&
      directives.none((directive) => directive.keepsFile) &&
      directives.every((directive) => directive._isComplete) &&
      (directives.lastOrNull?.end ?? 0) >= (tokens.all.lastOrNull?.end ?? 0);
}
