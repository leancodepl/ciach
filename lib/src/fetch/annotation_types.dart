/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/dart_syntax.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Position, Range, SymbolKind;

/// The types whose instances annotate declarations. A code generator reads the
/// fields of an annotation by their names, which leaves no reference.
final class AnnotationTypes {
  AnnotationTypes({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required HierarchyLookup hierarchies,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _hierarchies = hierarchies;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final HierarchyLookup _hierarchies;

  late final _areInAnnotations = CachedMap<Location, Future<bool>>(_find);

  /// The references to each name, which the searches for several types need.
  late final _refs = CachedMap<Location, Future<List<Location>>>(
    (name) => _fetch.referencesWithSyntax(
      _client,
      .parse(name.uri),
      name.range.start,
    ),
  );

  /// Whether an instance of [type] or of a subtype is used as an annotation or
  /// in the arguments of one, directly or through a constant.
  Future<bool> contains(Location type) => _areInAnnotations[type];

  Future<bool> _find(Location type) async {
    final names = await _namesOf(type);
    // The declarations that lead to the type are added on the way, and
    // searched too.
    final seen = names.toSet();
    for (var i = 0; i < names.length; i++) {
      final refs = await _refs[names[i]];
      if (refs.any(_sources.isInAnnotation)) {
        return true;
      }
      for (final ref in refs) {
        names.addAll((await _holdersOf(ref)).where(seen.add));
      }
    }
    return false;
  }

  /// Returns the names through which code can create an instance of [type] or
  /// of a subtype.
  Future<List<Location>> _namesOf(Location type) async => [
    for (final type in [type, ...await _hierarchies.subtypesOf(type)]) ...[
      type,
      ...await _namesInside(type),
    ],
  ];

  /// Returns the constructors and enum values of [type]. A dot shorthand uses
  /// one without naming the type, as `.app` does for `Scope.app`.
  Future<Iterable<Location>> _namesInside(Location type) async => membersOf(
    type,
    await _client.documentSymbol(.parse(type.uri)),
    (member) => const <SymbolKind>{
      .constructor,
      // The kind that the server gives an enum value.
      .enum$,
    }.contains(member.kind),
  );

  /// Returns the names of the declarations that hold what [ref] refers to: the
  /// top-level variable, static field or type alias around [ref], and the type
  /// whose `const` instances get it from a default value or an initializer, as
  /// in `const Holder([this.inject = const Inject()]);`.
  Future<List<Location>> _holdersOf(Location ref) async {
    final Location(:uri, range: Range(start: position)) = ref;
    final outer = symbolCovering(
      await _client.documentSymbol(.parse(uri)),
      position,
    );
    if (outer == null) {
      return const [];
    }
    final members = outer.children ?? const [];
    final inner = members.isEmpty ? outer : symbolCovering(members, position);
    return [
      if (inner != null && _isAlias(uri, inner))
        .new(uri: uri, range: inner.selectionRange),
      if (inner != outer && _isPartOfInstances(ref, type: outer, member: inner))
        ...await _namesOf(.new(uri: uri, range: outer.selectionRange)),
    ];
  }

  bool _isAlias(String uri, DocumentSymbol symbol) {
    final path = SourceIndex.pathOf(uri);
    return switch (symbol.kind) {
      .variable || .constant => true,
      .field => _sources.isStatic(path, symbol),
      _ =>
        _sources
                .semanticTokens(path)
                ?.startingAt(symbol.range.start)
                ?.isKeywordNamed('typedef') ??
            false,
    };
  }

  /// Whether [ref] is a value that the instances of [type] can get from its
  /// [member], a constructor or a field. [member] is `null` in the header of
  /// [type], where a primary constructor stands. An annotation needs a `const`
  /// constructor, so a type without the keyword doesn't count. A value comes
  /// after a `=` or `:`, unlike the type in `final Inject inject;`.
  bool _isPartOfInstances(
    Location ref, {
    required DocumentSymbol type,
    required DocumentSymbol? member,
  }) {
    final path = SourceIndex.pathOf(ref.uri);
    final declaration = member ?? type;
    return const <SymbolKind?>{
          null,
          .constructor,
          .field,
        }.contains(member?.kind) &&
        _hasValueBetween(path, declaration.range.start, ref.range.start) &&
        (_sources.hasKeyword('const', path: path, range: type.range) ?? false);
  }

  /// Whether a `=` or `:` is between [start] and [end] in [path].
  bool _hasValueBetween(String path, Position start, Position end) => _sources
      .syntax(path)
      .tokensBetween(
        _sources.offsetOf(path, start)!,
        _sources.offsetOf(path, end)!,
      )
      .any((token) => token.type == .EQ || token.type == .COLON);
}
