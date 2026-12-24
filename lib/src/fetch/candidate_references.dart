/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/fetch/member_probe.dart';
import 'package:ciach/src/fetch/reachable_types.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

/// Finds the references of the collected candidates.
///
/// The server searches the whole analysis root for a name without a leading
/// `_`, also when only one library can use the declaration. So the members of
/// a private type, and those of a type that no other package can reach, are
/// first looked up in the files that name their type.
final class CandidateReferences {
  CandidateReferences({
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required PublicApi? publicApi,
    required String rootPath,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _publicApi = publicApi,
       _rootPath = rootPath,
       _concurrency = concurrency;

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final PublicApi? _publicApi;
  final String _rootPath;
  final int _concurrency;

  /// Returns the references of [collected], without the candidates that
  /// another package can reach or whose references the server failed to find.
  ///
  /// The references of the `probed` candidates are some of their uses, not
  /// all. A member that the lookup finds no use of gets the server's full
  /// references.
  Future<
    ({
      List<Candidate> candidates,
      List<List<Location>> refsByCandidate,
      Set<Candidate> probed,
    })
  >
  of(
    LspClient client,
    ExposedTypes exposedTypes,
    List<Candidate> collected, {
    required Set<String> scannedPaths,
    required int totalFiles,
  }) async {
    final api = _publicApi;
    final gated = api == null
        ? const <Candidate>{}
        : collected.where(ReachableTypes.isGated).toSet();
    // These wait for the references of their types.
    final members = collected
        .where((c) => gated.contains(c) || _isNamedMemberOfPrivateType(c))
        .toSet();
    final first = await _fetchAll(
      client,
      collected.whereNot(members.contains).toList(),
      totalFiles: totalFiles,
    );
    if (members.isEmpty) {
      return (
        candidates: first.checked,
        refsByCandidate: first.refs,
        probed: const <Candidate>{},
      );
    }

    final reachable = api == null
        ? null
        : await ReachableTypes.find(
            exposedTypes: exposedTypes,
            sources: _sources,
            scannedPaths: scannedPaths,
            api: api,
            candidates: first.checked,
            refs: first.refs,
          );
    final filesByType = {
      for (final (i, type) in first.checked.indexed)
        if (type.isType)
          type.key: {
            type.path,
            for (final loc in first.refs[i]) SourceIndex.pathOf(loc.uri),
          },
    };
    final unsettled = members
        .where((m) => !gated.contains(m) || reachable!.isInternal(m))
        .toList();
    _log.info(
      'Looking up uses of ${plural(unsettled.length, 'member', 'members')} of private and unexported types…',
    );
    final probed = await probeMembers(
      client: client,
      sources: _sources,
      // The files that name a type are unknown when the type itself isn't
      // checked, for example because of `--kinds`.
      filesFor: (member) => filesByType[member.containerKey] ?? const {},
      members: unsettled,
      concurrency: _concurrency,
    );
    final last = await _fetchAll(
      client,
      probed.rest,
      totalFiles: probed.rest.map((c) => c.path).toSet().length,
    );
    return (
      candidates: [...first.checked, ...probed.used, ...last.checked],
      refsByCandidate: [...first.refs, ...probed.refs, ...last.refs],
      probed: probed.used.toSet(),
    );
  }

  /// Whether [candidate] is a member of a private type whose own name isn't
  /// private. The server finds the uses of a private name fast, and code uses
  /// the members of an extension without naming it.
  static bool _isNamedMemberOfPrivateType(Candidate candidate) =>
      candidate.isInPrivateType &&
      !candidate.hasPrivateName &&
      !candidate.isExtensionMember;

  /// Returns the server's full references of [candidates], with the semantic
  /// tokens of the files that they are in cached.
  Future<({List<Candidate> checked, List<List<Location>> refs})> _fetchAll(
    LspClient client,
    List<Candidate> candidates, {
    required int totalFiles,
  }) async {
    _log.info(
      'Checking references for ${plural(candidates.length, 'declaration', 'declarations')}…',
    );
    final fetched = await _fetch.references(
      client,
      candidates,
      totalFiles: totalFiles,
      rootPath: _rootPath,
    );
    await _fetch.semanticTokensFor(client, fetched.refs);
    return fetched;
  }
}
