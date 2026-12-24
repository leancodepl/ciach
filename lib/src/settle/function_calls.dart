/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

const _unreportedParameters =
    'Could not check how a function is used; its parameters are not reported.';

const _keptParameter = 'Could not find what passes this parameter; it is kept.';

/// Finds the calls of a function, method or constructor whose signature only
/// its calls fix.
final class FunctionCalls {
  FunctionCalls({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _hierarchies = .new(client);

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final HierarchyLookup _hierarchies;

  /// Whether a mixin application class has each class, given by the position of
  /// its name, as its superclass.
  late final _mixinApplicationSuperclasses =
      CachedMap<({Uri uri, Position name}), Future<bool>>(
        (type) async => (await _referencesAt(type.uri, type.name))
            .whereNot(_sources.isDocReference)
            .any((ref) => _sources.isMixinApplicationSuperclass(ref) ?? true),
      );

  /// Returns the calls of [owner], or `null` when something other than its
  /// calls fixes its signature: a member that it overrides, that overrides it
  /// or that a subtype inherits along with it, a mixin application class that
  /// copies its constructor, or a reference that tears it off. `null` also
  /// when the server can't tell.
  Future<List<Location>?> of(Candidate owner) async {
    final name = owner.symbol.selectionRange.start;
    try {
      if (switch (owner.symbol.kind) {
        // Without `@override`, only the server knows that a method overrides
        // another one.
        .method =>
          (await _client.implementations(owner.uri, name)).isNotEmpty ||
              await _client.superOf(owner.uri, name) != null ||
              await _isInheritedAlongWithAnother(owner),
        .constructor => await _isMixinApplicationSuperclass(owner),
        _ => false,
      }) {
        return null;
      }
      final refs = await _referencesAt(owner.uri, name);
      return refs.any(_tearsOff)
          ? null
          : refs.whereNot(_sources.isDocReference).toList();
    } on LspRequestException catch (e) {
      recordProblem(
        _unreportedParameters,
        e,
        path: owner.path,
        position: name,
        name: owner.symbol.declarationName(owner.container),
      );
      return null;
    }
  }

  /// Returns the references to [parameter] of [owner], and fetches the tokens
  /// of their files. Returns `null` when a constructor of a subclass passes
  /// [parameter] on as `super.x`, which is no argument of a call, or when the
  /// server can't tell.
  Future<List<Location>?> referencesToParameter(
    Candidate owner,
    SemanticToken parameter,
  ) async {
    try {
      final refs = await _client.references(owner.uri, parameter.start);
      await _fetch.semanticTokensFor(_client, [refs]);
      return refs.any(_sources.isSuperParameter) ? null : refs;
    } on LspRequestException catch (e) {
      recordProblem(
        _keptParameter,
        e,
        path: owner.path,
        position: parameter.start,
        name: parameter.text,
      );
      return null;
    }
  }

  /// Returns the references to the declaration named at [name] in [uri], and
  /// fetches the tokens and the syntax node at each one.
  Future<List<Location>> _referencesAt(Uri uri, Position name) async {
    final refs = await _client.references(uri, name);
    await _fetch.semanticTokensFor(_client, [refs]);
    await _fetch.fetchSelectionRangesAt(_client, [
      for (final ref in refs)
        (path: SourceIndex.pathOf(ref.uri), position: ref.range.start),
    ]);
    return refs;
  }

  /// Whether a subtype inherits the method [owner] along with a method of
  /// another type, as `Both` inherits `Right.method` along with `Left.method`
  /// in `class Both extends Right implements Left {}`. A call of
  /// `Left.method` can then run [owner], and `Both` compiles only while the
  /// two signatures match.
  Future<bool> _isInheritedAlongWithAnother(Candidate owner) async =>
      owner.isClassOrMixinMember &&
      (await _hierarchies.inheritedAlongWith(
        .new(
          uri: owner.uri.toString(),
          range: owner.containerSymbol!.selectionRange,
        ),
        .of(owner.symbol),
      )).isNotEmpty;

  /// Whether the class of the constructor [owner] is the superclass of a
  /// mixin application class, as `A` is in `class B = A with M;`. `B` gets a
  /// constructor with the same parameters for each constructor of `A`, and
  /// calls of it pass their arguments on. A reference whose syntax is unknown
  /// counts as one.
  Future<bool> _isMixinApplicationSuperclass(Candidate owner) async =>
      await owner.containerOutline?.element.range?.start.let(
        (name) => _mixinApplicationSuperclasses[(uri: owner.uri, name: name)],
      ) ??
      false;

  /// Whether [ref] uses the function it names other than by calling it. A
  /// doc comment link uses nothing.
  bool _tearsOff(Location ref) =>
      !_sources.isDocReference(ref) && !_sources.isCall(ref);
}
