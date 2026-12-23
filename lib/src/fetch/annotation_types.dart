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
import 'package:pro_lsp/pro_lsp.dart' show Location, SymbolKind;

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
    final types = [type, ...await _hierarchies.subtypesOf(type)];
    final names = [
      for (final type in types) ...[type, ...await _namesInside(type)],
    ];
    // The constants and type aliases that lead to the type are added on the
    // way, and searched too.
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
        if (await _aliasAround(ref) case final alias? when seen.add(alias)) {
          names.add(alias);
        }
      }
    }
    return false;
  }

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

  /// Returns the name of the top-level variable, static field or type alias
  /// whose declaration holds [ref], if any.
  Future<Location?> _aliasAround(Location ref) async {
    final position = ref.range.start;
    var symbol = symbolCovering(
      await _client.documentSymbol(.parse(ref.uri)),
      position,
    );
    if (symbol?.children case final members? when members.isNotEmpty) {
      symbol = symbolCovering(members, position);
    }
    if (symbol == null) {
      return null;
    }
    final isAlias =
        const <SymbolKind>{
          .variable,
          .constant,
          .field,
        }.contains(symbol.kind) ||
        (_sources
                .semanticTokens(SourceIndex.pathOf(ref.uri))
                ?.startingAt(symbol.range.start)
                ?.isKeywordNamed('typedef') ??
            false);
    return isAlias ? .new(uri: ref.uri, range: symbol.selectionRange) : null;
  }
}
