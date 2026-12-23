/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, Range, SymbolKind;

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

  /// Whether an annotation holds an instance of [type] or of a subtype, as
  /// `@Inject()` and `@Module([Inject()])` do, and `@inject` with
  /// `const inject = Inject();`.
  Future<bool> contains(Location type) => _areInAnnotations[type];

  Future<bool> _find(Location type) async {
    final names = await _namesOf(type);
    // The declarations that lead to the type are added on the way, and
    // searched too.
    final seen = names.toSet();
    for (var i = 0; i < names.length; i++) {
      final Location(:uri, :range) = names[i];
      final refs = await _fetch.referencesWithSyntax(
        _client,
        .parse(uri),
        range.start,
      );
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

  /// Returns the constructors and enum values of [type]. A dot shorthand such
  /// as `.app` uses one without naming the type.
  Future<Iterable<Location>> _namesInside(Location type) async =>
      symbolNamedAt(
            await _client.documentSymbol(.parse(type.uri)),
            type.range.start,
          )?.children
          ?.where(
            (member) => const <SymbolKind>{
              .constructor,
              // The kind that the server gives an enum value.
              .enum$,
            }.contains(member.kind),
          )
          .map((member) => .new(uri: type.uri, range: member.selectionRange)) ??
      const [];

  /// Returns the names of the declarations that hold what [ref] refers to: the
  /// top-level variable, field or type alias around [ref], and the type whose
  /// `const` instances get it from a default value or an initializer, as in
  /// `const Holder([this.inject = const Inject()]);`.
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
      if (inner != outer && _isPartOfInstances(ref, outer, inner))
        ...await _namesOf(.new(uri: uri, range: outer.selectionRange)),
    ];
  }

  bool _isAlias(String uri, DocumentSymbol symbol) =>
      const <SymbolKind>{.variable, .constant, .field}.contains(symbol.kind) ||
      (_sources
              .semanticTokens(SourceIndex.pathOf(uri))
              ?.startingAt(symbol.range.start)
              ?.isKeywordNamed('typedef') ??
          false);

  /// Whether [ref] is a value that the instances of [type] can get from its
  /// [member], a constructor or a field. [member] is `null` in the header of
  /// [type], where a primary constructor stands. An annotation needs a `const`
  /// constructor, so a type without the keyword doesn't count.
  bool _isPartOfInstances(
    Location ref,
    DocumentSymbol type,
    DocumentSymbol? member,
  ) {
    final path = SourceIndex.pathOf(ref.uri);
    final declaration = member ?? type;
    return const <SymbolKind?>{
          null,
          .constructor,
          .field,
        }.contains(member?.kind) &&
        (_sources
                .textOf(
                  path,
                  .new(start: declaration.range.start, end: ref.range.start),
                )
                ?.contains(RegExp('[=:]')) ??
            false) &&
        (_sources
                .semanticTokens(path)
                ?.between(type.range.start, type.range.end)
                .any((token) => token.isKeywordNamed('const')) ??
            false);
  }
}
