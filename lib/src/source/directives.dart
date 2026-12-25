import 'package:analyzer/dart/ast/ast.dart' hide Directive;
import 'package:analyzer/dart/ast/ast.dart' as ast show Directive;
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';

/// A `library`, `import`, `export`, `part` or `part of` directive.
extension type Directive(ast.Directive _node) {
  /// The directives of the file with [content]. Offsets index [content].
  static Iterable<Directive> allIn(String content) =>
      parseDart(content).unit.directives.map(Directive.new);

  /// The `import` directives of the file with [content].
  static Iterable<Directive> importsIn(String content) =>
      allIn(content).where((directive) => directive.isImport);

  bool get isImport => _node is ImportDirective;

  bool get isExport => _node is ExportDirective;

  bool get isPart => _node is PartDirective;

  bool get isPartOf => _node is PartOfDirective;

  /// Whether annotations, which a tool may read, come before [start].
  bool get isAnnotated => _node.metadata.isNotEmpty;

  /// Where the keyword starts.
  int get start => _node.firstTokenAfterCommentAndMetadata.offset;

  int get end => _node.end;

  /// Whether the file that holds it is needed even when it has no
  /// declarations: other files use code through an `export` or a `part`, and a
  /// code generator may read annotations such as `@GenerateMocks([A])`.
  bool get keepsFile => isAnnotated || isExport || isPart;

  /// Whether it is an `import … deferred as …`, whose prefix has uses that name
  /// no declaration, such as `prefix.loadLibrary()`.
  bool get isDeferred => switch (_node) {
    ImportDirective(:final deferredKeyword) => deferredKeyword != null,
    _ => false,
  };

  /// Whether it has an `if (…)` clause.
  bool get isConditional => switch (_node) {
    NamespaceDirective(:final configurations) => configurations.isNotEmpty,
    _ => false,
  };

  /// The URIs it names, the default one first.
  List<String> get uris => [
    ?switch (_node) {
      UriBasedDirective(:final uri) => uri,
      PartOfDirective(:final uri) => uri,
      _ => null,
    }?.stringValue,
    if (_node case NamespaceDirective(:final configurations))
      for (final configuration in configurations)
        ?configuration.uri.stringValue,
  ];

  /// The names that its `show` clauses let through, or `null` when it has
  /// none.
  Set<String>? get shown => _combinators
      .whereType<ShowCombinator>()
      .map((clause) => _namesOf(clause.shownNames))
      .fold(null, (shown, names) => shown?.intersection(names) ?? names);

  /// The names that its `hide` clauses leave out.
  Set<String> get hidden => {
    for (final clause in _combinators.whereType<HideCombinator>())
      ..._namesOf(clause.hiddenNames),
  };

  Iterable<Combinator> get _combinators => switch (_node) {
    NamespaceDirective(:final combinators) => combinators,
    _ => const [],
  };

  static Set<String> _namesOf(Iterable<SimpleIdentifier> identifiers) => {
    for (final identifier in identifiers) identifier.name,
  };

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
  final result = parseDart(content);
  return result.errors.isEmpty &&
      result.unit.declarations.isEmpty &&
      result.unit.directives.map(Directive.new).none((d) => d.keepsFile);
}
