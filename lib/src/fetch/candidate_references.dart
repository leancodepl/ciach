/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/fetch/member_probe.dart';
import 'package:ciach/src/fetch/reachable_types.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/directives.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

/// The references of each candidate left to check. The references of the
/// `probed` candidates are some of their uses, not all.
typedef FetchedCandidates = ({
  Map<Candidate, List<Location>> refsByCandidate,
  Set<Candidate> probed,
});

/// Finds the references of the collected candidates.
///
/// The server searches the whole analysis root for a name without a leading
/// `_`, also when only one library can use the declaration. So the members of
/// a private type, and those of a type that no other package can reach, are
/// first looked up in the files that name their type.
final class CandidateReferences {
  CandidateReferences({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required PublicApi? publicApi,
    required PackageResolver packages,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _publicApi = publicApi,
       _packages = packages,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final PublicApi? _publicApi;
  final PackageResolver _packages;
  final int _concurrency;

  /// Returns the references of [collected], without the candidates that
  /// another package can reach or whose references the server failed to find.
  ///
  /// A member that the lookup finds no use of gets the server's full
  /// references.
  Future<FetchedCandidates> of(
    ExposedTypes exposedTypes,
    List<Candidate> collected, {
    required Set<String> scannedPaths,
    required int totalFiles,
  }) async {
    // Only the library of a private name can use it, but the server searches
    // all subtypes of the type for each member, which takes seconds when there
    // are hundreds of them. For a type without subtypes, the server's search
    // is faster than the lookup.
    final libraryFiles = CachedMap<String, Set<String>?>(
      (path) => libraryOf(path, _packages)?.let(
        (library) => {
          ...filesOfLibrary(library, _packages),
        }.where((file) => File(file).existsSync()).toSet(),
      ),
    );
    final candidatesToProbe = collected
        .where(
          (c) =>
              c.isClassOrMixinMember &&
              c.hasPrivateName &&
              libraryFiles[c.path] != null,
        )
        .toList();
    final typesWithSubtypes = {
      ...(await mapPooled(
        {for (final c in candidatesToProbe) c.parent!}.toList(),
        _concurrency,
        (type) async => await _hasSubtypes(type) ? type : null,
      )).nonNulls,
    };
    final privateMembers = candidatesToProbe
        .where((c) => typesWithSubtypes.contains(c.parent))
        .toSet();
    // These wait for the references of their types.
    final members = collected
        .where(
          (c) =>
              c.isUsedThroughType && (_publicApi != null || c.isInPrivateType),
        )
        .toSet();
    final first = await _fetchAll(
      collected
          .whereNot((c) => members.contains(c) || privateMembers.contains(c))
          .toList(),
      totalFiles: totalFiles,
    );
    if (members.isEmpty && privateMembers.isEmpty) {
      return (refsByCandidate: first, probed: const <Candidate>{});
    }

    final reachable = await _publicApi?.let(
      (api) => ReachableTypes.find(
        exposedTypes: exposedTypes,
        sources: _sources,
        scannedPaths: scannedPaths,
        api: api,
        refsByCandidate: first,
      ),
    );
    final unsettled = members
        .where((m) => m.isInPrivateType || (reachable?.isInternal(m) ?? false))
        .followedBy(privateMembers)
        .toList();
    final types = {for (final member in unsettled) member.containerKey};
    _log.info(
      'Looking up uses of ${plural(unsettled.length, 'member', 'members')} of private and unexported types…',
    );
    final filesByType = {
      for (final MapEntry(key: type, value: refs) in first.entries)
        if (types.contains(type.key))
          type.key: {
            type.path,
            for (final loc in refs) SourceIndex.pathOf(loc.uri),
          },
    };
    for (final member in privateMembers) {
      (filesByType[member.containerKey!] ??= {}).addAll(
        libraryFiles[member.path]!,
      );
    }
    await _fetch.semanticTokensOf(filesByType.values.flattened.toSet());
    final probed = await probeMembers(
      client: _client,
      sources: _sources,
      members: unsettled,
      filesByType: filesByType,
      concurrency: _concurrency,
    );
    final last = await _fetchAll(
      probed.rest,
      totalFiles: probed.rest.map((c) => c.path).toSet().length,
    );
    return (
      refsByCandidate: {...first, ...probed.used, ...last},
      probed: probed.used.keys.toSet(),
    );
  }

  Future<bool> _hasSubtypes(Candidate type) async {
    try {
      final start = type.symbol.selectionRange.start;
      return (await _client.implementations(type.uri, start)).isNotEmpty;
    } on LspRequestException {
      return false;
    }
  }

  /// Returns the server's full references of [candidates], with the semantic
  /// tokens of the files that they are in cached.
  Future<Map<Candidate, List<Location>>> _fetchAll(
    List<Candidate> candidates, {
    required int totalFiles,
  }) async {
    _log.info(
      'Checking references for ${plural(candidates.length, 'declaration', 'declarations')}…',
    );
    final fetched = await _fetch.references(candidates, totalFiles: totalFiles);
    await _fetch.semanticTokensFor(fetched.values);
    return fetched;
  }
}
