/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Resolves the classes that the entry-point rules read: the class of each
/// annotation that creates an object, such as `@DarkPreview()` or `@preview`,
/// and the supertypes of each class. A rule can then match a subtype of the
/// class that it names.
library;

import 'dart:io';

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/hover_text.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/declared_values.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:package_config/package_config.dart';
import 'package:path/path.dart' as p;
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, TypeHierarchyItem;

const _unresolvedAnnotation =
    'Could not resolve the class of this annotation; the declaration that it annotates may be reported.';

const _unresolvedClass =
    'Could not resolve the supertypes of this class; its members may be reported.';

const _unresolvedStruct =
    'Could not resolve the supertypes of this class; its unused fields are not reported.';

/// A class with all its supertypes.
typedef _Hierarchy = ({ResolvedClass type, Set<ResolvedClass> supertypes});

/// The classes of the annotations and the supertypes of the classes in the
/// scanned files, resolved only as far as the entry-point rules that apply to
/// each file read them.
final class ResolvedClasses {
  ResolvedClasses(this._sources, this._entryPoints);

  final SourceIndex _sources;
  final EntryPoints _entryPoints;
  final _packages = PackageResolver();

  /// The classes that the annotations create, by the file and the position
  /// of the name that the annotation's `@` is followed by: `Preview` in
  /// `@Preview()`, `preview` in `@preview`.
  final _annotationClasses = <(String, Position), List<AnnotationClass>>{};

  /// The supertypes of each class, by the file and the position of the
  /// class's name.
  final _byClassName = <(String, Position), Set<ResolvedClass>>{};

  /// The classes for which [isStruct] returns true, by the file and the
  /// position of the class's name.
  final _structs = <(String, Position)>{};

  /// The classes that a definition declares, by its file and position. The
  /// same annotation in many places has the same definition.
  final _byDefinition = <(String, Position), Future<List<_Hierarchy>>>{};

  /// The classes of the objects that a constant holds, by the position of
  /// its definition.
  final _byConstant = <(String, Position), Future<List<AnnotationClass>>>{};

  /// Resolves the annotations among [tokens] and the classes among [symbols],
  /// the semantic tokens and the document symbols of the open file [path] at
  /// [relativePath], so that [annotationClassesOf], [supertypesOf] and
  /// [isStruct] can return them. A class with no `extends`, `with` or `implements` clause,
  /// whose only supertype is `Object`, gets no supertypes.
  Future<void> resolve(
    LspClient client,
    String path,
    String relativePath,
    List<SemanticToken> tokens,
    List<DocumentSymbol> symbols,
  ) async {
    final lookups = _entryPoints.lookupsIn(relativePath);
    if (lookups.isEmpty) {
      return;
    }
    final config = _packages.configOf(p.dirname(path));
    // One name written the same way names one class everywhere in a file,
    // such as `JsonKey` in `@JsonKey(...)` on every field.
    final constructorDefinitions = <String, Future<List<Location>>>{};
    await Future.wait([
      if (lookups.contains(ServerLookup.annotationClasses))
        for (final name in tokens.annotationNames())
          _resolveAnnotation(
            client,
            config,
            path,
            name,
            name.readsConstant
                ? client.definition(File(path).uri, name.token.start)
                : constructorDefinitions[name.written] ??= client.definition(
                    File(path).uri,
                    name.token.start,
                  ),
          ),
      if (lookups.contains(ServerLookup.supertypes))
        for (final symbol in symbols.where(
          (s) => s.kind == .class$ && _hasSupertypeClause(tokens, s),
        ))
          _resolveClass(client, config, path, symbol),
      if (lookups.contains(ServerLookup.structs))
        for (final symbol in symbols.where(
          // The fields of a struct have to be `external`.
          (s) =>
              s.kind == .class$ &&
              _hasKeyword(tokens, s, const {'external'}) &&
              _hasKeyword(tokens, s, const {'extends'}),
        ))
          _resolveStruct(client, path, symbol),
    ]);
  }

  /// Returns the classes that the annotations among [leadingMetadata], the
  /// doc comment and annotation tokens of a declaration in [path], create.
  List<AnnotationClass> annotationClassesOf(
    String path,
    Iterable<SemanticToken> leadingMetadata,
  ) => [
    for (final token in leadingMetadata)
      ...?_annotationClasses[(path, token.start)],
  ];

  /// Whether the class [symbol] has an `extends`, `with` or `implements`
  /// clause. A type parameter bound, as in `class Box<T extends num>`, also
  /// counts, which costs only a request.
  static bool _hasSupertypeClause(
    List<SemanticToken> tokens,
    DocumentSymbol symbol,
  ) => _hasKeyword(tokens, symbol, const {'extends', 'with', 'implements'});

  /// Whether one of [keywords] is in the declaration [symbol].
  static bool _hasKeyword(
    List<SemanticToken> tokens,
    DocumentSymbol symbol,
    Set<String> keywords,
  ) => tokens
      .between(symbol.range.start, symbol.range.end)
      .any((token) => token.isKeyword && keywords.contains(token.text));

  /// Returns all the supertypes of the class [symbol] in [path].
  Set<ResolvedClass> supertypesOf(String path, DocumentSymbol symbol) =>
      _byClassName[(path, symbol.selectionRange.start)] ?? const {};

  /// Whether the class [symbol] in [path] extends `Struct` or `Union` from
  /// `dart:ffi`. Also true when its supertypes can't be resolved, so that
  /// the fields of a class that may be a struct are kept.
  bool isStruct(String path, DocumentSymbol symbol) =>
      _structs.contains((path, symbol.selectionRange.start));

  /// Records the class of the annotation called [name]. [definitions] are the
  /// definitions of the name. Records nothing when the class can't be
  /// resolved.
  Future<void> _resolveAnnotation(
    LspClient client,
    PackageConfig? config,
    String path,
    AnnotationName name,
    Future<List<Location>> definitions,
  ) async {
    final (:token, :readsConstant, :argument, written: _) = name;
    try {
      final classes = await Future.wait([
        for (final definition in await definitions)
          if (readsConstant)
            _heldBy(client, config, definition)
          else
            _createdBy(client, config, definition, argument),
      ]);
      _annotationClasses[(path, token.start)] = classes.flattened.toList();
    } on LspRequestException catch (e) {
      recordProblem(
        _unresolvedAnnotation,
        e,
        path: path,
        position: token.start,
      );
    }
  }

  /// Records the supertypes of the class [symbol].
  Future<void> _resolveClass(
    LspClient client,
    PackageConfig? config,
    String path,
    DocumentSymbol symbol,
  ) async {
    final name = symbol.selectionRange.start;
    try {
      final items = await client.typeHierarchyItems(File(path).uri, name);
      final hierarchies = await Future.wait([
        for (final item in items) _hierarchyOf(client, config, item),
      ]);
      _byClassName[(path, name)] = {
        for (final (:supertypes, type: _) in hierarchies) ...supertypes,
      };
    } on LspRequestException catch (e) {
      recordProblem(_unresolvedClass, e, path: path, position: name);
    }
  }

  /// Records the class [symbol] if [isStruct] should return true for it.
  Future<void> _resolveStruct(
    LspClient client,
    String path,
    DocumentSymbol symbol,
  ) async {
    final name = symbol.selectionRange.start;
    try {
      final items = await client.typeHierarchyItems(File(path).uri, name);
      final supertypes = (await Future.wait(
        items.map(client.supertypes),
      )).flattened;
      final packages = await Future.wait([
        for (final type in supertypes)
          if (const {'Struct', 'Union'}.contains(type.name))
            client
                .hover(.parse(type.uri), type.selectionRange.start)
                .then((hover) => hover?.let(declaringPackageIn)),
      ]);
      // The server lists `Object` in place of a superclass that it can't
      // resolve.
      if (supertypes.isEmpty ||
          supertypes.any((type) => type.name == 'Object') ||
          packages.any((package) => package == null || package == 'dart:ffi')) {
        _structs.add((path, name));
      }
    } on LspRequestException catch (e) {
      _structs.add((path, name));
      recordProblem(_unresolvedStruct, e, path: path, position: name);
    }
  }

  /// Returns the classes declared at [definition] with their supertypes. For
  /// a typedef, which declares no class, they are those of the type that it
  /// names.
  Future<List<_Hierarchy>> _declaredAt(
    LspClient client,
    PackageConfig? config,
    Location definition,
  ) => _byDefinition[(definition.uri, definition.range.start)] ??=
      _requestDeclaredAt(client, config, definition);

  /// Requests the classes declared at [definition] with their supertypes
  /// from [client].
  Future<List<_Hierarchy>> _requestDeclaredAt(
    LspClient client,
    PackageConfig? config,
    Location definition,
  ) async {
    final items = await client.typeHierarchyItems(
      .parse(definition.uri),
      definition.range.start,
    );
    return items.isEmpty
        ? [
            for (final AnnotationClass(:type, :supertypes) in await _heldBy(
              client,
              config,
              definition,
            ))
              (type: type, supertypes: supertypes),
          ]
        : await Future.wait([
            for (final item in items) _hierarchyOf(client, config, item),
          ]);
  }

  /// Returns the classes of the objects that the constant declared at
  /// [definition] holds, with their supertypes: `Preview` for
  /// `const preview = Preview();`. It follows a constant that holds another
  /// one, and a typedef, whose value is the type that it names. Returns
  /// nothing for a value that no constructor call creates, such as a list.
  Future<List<AnnotationClass>> _heldBy(
    LspClient client,
    PackageConfig? config,
    Location definition,
  ) => _byConstant[(definition.uri, definition.range.start)] ??= _requestHeldBy(
    client,
    config,
    definition,
  );

  /// Requests the classes of the objects that the constant declared at
  /// [definition] holds, with their supertypes, from [client].
  Future<List<AnnotationClass>> _requestHeldBy(
    LspClient client,
    PackageConfig? config,
    Location definition,
  ) async {
    final path = SourceIndex.pathOf(definition.uri);
    final tokens = await _sources.semanticTokensOf(client, path);
    final value = valueNameAfter(
      _sources,
      path,
      tokens,
      definition.range.start,
    );
    final readsConstant = switch (value?.type) {
      'class' || 'type' => false,
      'property' || 'variable' => true,
      _ => null,
    };
    if (value == null || readsConstant == null) {
      return const [];
    }
    final definitions = await client.definition(
      .parse(definition.uri),
      value.start,
    );
    final classes = await Future.wait([
      for (final definition in definitions)
        if (readsConstant)
          _heldBy(client, config, definition)
        else
          _createdBy(
            client,
            config,
            definition,
            callArgumentAfter(_sources, path, tokens, value),
          ),
    ]);
    return classes.flattened.toList();
  }

  /// Returns the classes declared at [definition], as [_declaredAt] does, for
  /// a constructor call whose first argument is [argument].
  Future<List<AnnotationClass>> _createdBy(
    LspClient client,
    PackageConfig? config,
    Location definition,
    String? argument,
  ) async => [
    for (final (:type, :supertypes) in await _declaredAt(
      client,
      config,
      definition,
    ))
      .new(type, supertypes, argument: argument),
  ];

  /// Returns the class of [item] with all its supertypes. Their packages are
  /// those that [config] gives the files that declare them.
  Future<_Hierarchy> _hierarchyOf(
    LspClient client,
    PackageConfig? config,
    TypeHierarchyItem item,
  ) async {
    final type = _classOf(config, item);
    final supertypes = await client.allSupertypes(item);
    return (
      type: type,
      supertypes: {
        for (final supertype in supertypes) _classOf(config, supertype),
      }..remove(type),
    );
  }

  /// Returns the class that [item] names. The server names a generic class
  /// `Story<T>`.
  static ResolvedClass _classOf(
    PackageConfig? config,
    TypeHierarchyItem item,
  ) => .new(
    item.name.withoutTypeArguments,
    config?.packageOf(.parse(item.uri))?.name,
  );
}
