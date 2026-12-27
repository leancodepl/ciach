/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// @docImport 'package:ciach/src/settle/reference_classifier.dart';
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

typedef _Site = ({String path, Position position});

/// A secondary check for declarations that appear to have zero references.
/// Before one is reported unused, a `textDocument/definition` lookup confirms
/// whether any use actually resolves back to it; candidate use-sites come from
/// semantic tokens, and a site counts only when definition resolves it to a
/// declaration under analysis, so correctness comes from that confirmation
/// (candidate-finding only needs to be over-inclusive) and live code is never
/// dropped. It self-deactivates: when references are already complete, a
/// zero-reference declaration is genuinely dead, nothing resolves to it, and
/// this is a no-op.
class CrossLibraryReferences {
  const CrossLibraryReferences._(this._usageByDecl);

  /// Recovered declaration position -> every usage site that confirmed it,
  /// so dropping a dead one never drops a live one.
  final Map<DeclarationPosition, Set<_Site>> _usageByDecl;

  static const empty = CrossLibraryReferences._({});

  static const _unresolvedSite =
      'Could not resolve a possible use; check findings before removing.';

  /// Over-inclusive on purpose: the `definition` confirmation, not this set, is
  /// what makes the recovery correct.
  static const _memberTokenTypes = {
    'class',
    'method',
    'enum',
    'enumMember',
    'property',
    'variable',
    'function',
    'type',
  };

  /// Only the [emptyRefNames] (simple names of the zero-reference [candidates])
  /// are probed, so a package with no false positives issues no extra requests.
  /// The sites of the [reportedRefs] are not: the server already resolved
  /// them.
  static Future<CrossLibraryReferences> resolve({
    required LspClient client,
    required SourceIndex sources,
    required Iterable<Candidate> candidates,
    required Set<String> emptyRefNames,
    required Iterable<Location> reportedRefs,
    required int concurrency,
  }) async {
    if (emptyRefNames.isEmpty) {
      return empty;
    }

    final byPosition = <DeclarationPosition, Candidate>{
      for (final candidate in candidates) candidate.namePosition: candidate,
    };
    final reported = reportedRefs.map(_positionOfLocation).toSet();

    final sites = [
      for (final path in sources.scannedPaths)
        ..._collectSites(
          sources: sources,
          path: path,
          names: emptyRefNames,
          skipped: (position) =>
              byPosition.containsKey(position) || reported.contains(position),
        ),
    ];
    if (sites.isEmpty) {
      return empty;
    }

    final perSite = await mapPooled(sites, concurrency, (site) async {
      try {
        return await client.definition(File(site.path).uri, site.position);
      } on LspRequestException catch (e) {
        recordProblem(
          _unresolvedSite,
          e,
          path: site.path,
          position: site.position,
        );
        return const <Location>[];
      }
    });

    final usageByDecl = <DeclarationPosition, Set<_Site>>{};
    // Uses resolving to a non-candidate (e.g. an override), by name.
    final elsewhere = <String, Map<DeclarationPosition, Set<_Site>>>{};
    for (final (i, (:path, :position, :name)) in sites.indexed) {
      final site = (path: path, position: position);
      for (final loc in perSite[i]) {
        final pos = _positionOfLocation(loc);
        if (byPosition[pos] case final declaration?) {
          if (!_isSelfUse(site, declaration)) {
            usageByDecl.putIfAbsent(pos, () => {}).add(site);
          }
        } else if (pos != (path: path, name: position)) {
          // Skip a declaration's own name.
          elsewhere
              .putIfAbsent(name, () => {})
              .putIfAbsent(pos, () => {})
              .add(site);
        }
      }
    }
    await _recoverThroughOverrides(
      client: client,
      candidates: candidates,
      elsewhere: elsewhere,
      usageByDecl: usageByDecl,
      concurrency: concurrency,
    );
    return ._(usageByDecl);
  }

  /// A use resolving to an override keeps the member it overrides alive.
  static Future<void> _recoverThroughOverrides({
    required LspClient client,
    required Iterable<Candidate> candidates,
    required Map<String, Map<DeclarationPosition, Set<_Site>>> elsewhere,
    required Map<DeclarationPosition, Set<_Site>> usageByDecl,
    required int concurrency,
  }) async {
    final members = candidates
        .where(
          (candidate) =>
              candidate.container != null &&
              elsewhere.containsKey(simpleName(candidate.symbol.name)) &&
              !usageByDecl.containsKey(candidate.namePosition),
        )
        .toList();
    if (members.isEmpty) {
      return;
    }
    final perMember = await mapPooled(members, concurrency, (member) async {
      try {
        return await client.implementations(
          member.uri,
          member.symbol.selectionRange.start,
        );
      } on LspRequestException catch (e) {
        recordProblem(
          _unresolvedSite,
          e,
          path: member.path,
          position: member.symbol.selectionRange.start,
          name: member.symbol.name,
        );
        return const <Location>[];
      }
    });
    for (final (i, member) in members.indexed) {
      final uses = elsewhere[simpleName(member.symbol.name)]!;
      for (final loc in perMember[i]) {
        if (uses[_positionOfLocation(loc)] case final sites?) {
          usageByDecl.putIfAbsent(member.namePosition, () => {}).addAll(sites);
        }
      }
    }
  }

  /// Whether [token] is a use of a local variable, which carries no
  /// modifiers.
  static bool _isLocalVariable(SemanticToken token) =>
      token.type == 'variable' && token.modifiers.isEmpty;

  /// Whether [token] declares something. The server marks a name in a `show`
  /// or `hide` combinator, after [lastKeyword], as a declaration too, though
  /// it uses what it names.
  static bool _isDeclaration(SemanticToken token, String? lastKeyword) =>
      token.isDeclaration && !const {'show', 'hide'}.contains(lastKeyword);

  static DeclarationPosition _positionOfLocation(Location loc) =>
      (path: SourceIndex.pathOf(loc.uri), name: loc.range.start);

  bool isRecovered(Candidate candidate) =>
      _usageByDecl.containsKey(candidate.namePosition);

  /// These recoveries plus [other]'s; this one's sites come first.
  CrossLibraryReferences merged(CrossLibraryReferences other) => ._({
    ...other._usageByDecl,
    for (final MapEntry(key: decl, value: sites) in _usageByDecl.entries)
      decl: {...sites, ...?other._usageByDecl[decl]},
  });

  /// The recoveries less the usage sites (absolute path, position) that pass
  /// [test].
  CrossLibraryReferences whereNot(
    bool Function(String path, Position position) test,
  ) {
    bool keep(_Site site) => !test(site.path, site.position);
    return ._({
      for (final MapEntry(key: decl, value: sites) in _usageByDecl.entries)
        if (sites.where(keep).toSet() case final kept when kept.isNotEmpty)
          decl: kept,
    });
  }

  /// Every usage site that recovered [candidate].
  Iterable<({String path, Position position})> recoveredUsages(
    Candidate candidate,
  ) => _usageByDecl[candidate.namePosition] ?? const {};

  /// Whether the use at [site] sits inside the very declaration it resolved
  /// to, as a recursive call does, or in a `values` list that FlutterGen
  /// generated. [ReferenceClassifier.isSelfReference] discounts the same shapes
  /// in the reference search; a probe must not recover them.
  static bool _isSelfUse(_Site site, Candidate declaration) =>
      declaration.isOwnUse(path: site.path, position: site.position);

  static Iterable<({String path, Position position, String name})>
  _collectSites({
    required SourceIndex sources,
    required String path,
    required Set<String> names,
    required bool Function(DeclarationPosition position) skipped,
  }) sync* {
    if (sources.semanticTokens(path) case final tokens?) {
      String? lastKeyword;
      for (final token in tokens) {
        if (token.isKeyword) {
          lastKeyword = token.text;
          continue;
        }
        // A declaration's own name resolves to itself, a reported reference
        // to what the server said, and a doc link is not a use. Neither is a
        // local variable: the server marks a use of a top-level variable or a
        // field as a property, and `this.field` as an instance variable.
        if (_memberTokenTypes.contains(token.type) &&
            !_isLocalVariable(token) &&
            !_isDeclaration(token, lastKeyword) &&
            names.contains(token.text) &&
            !skipped((path: path, name: token.start)) &&
            !sources.isDocLine(path, token.line)) {
          yield (path: path, position: token.start, name: token.text);
        }
      }
    }
  }
}
