/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/fetch/member_probe.dart';
import 'package:ciach/src/fetch/message_mentions.dart';
import 'package:ciach/src/fetch/message_namesakes.dart';
import 'package:ciach/src/fetch/reachable_types.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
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
///
/// The messages of `gen-l10n` are looked up by their own names instead. There
/// can be thousands of them, each with an override for every locale, which
/// makes their references slow to find.
final class CandidateReferences {
  CandidateReferences({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required PublicApi? publicApi,
    required String analysisRoot,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _publicApi = publicApi,
       _analysisRoot = analysisRoot,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final PublicApi? _publicApi;
  final String _analysisRoot;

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
    // These wait for the references of their types.
    final members = collected
        .where(
          (c) =>
              c.isUsedThroughType &&
              (_publicApi != null || c.isInPrivateType || _isTranslation(c)),
        )
        .toSet();
    final first = await _fetchAll(
      collected.whereNot(members.contains).toList(),
      totalFiles: totalFiles,
    );
    if (members.isEmpty) {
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
        .where((m) => m.isInPrivateType || (reachable?.isInternal(m) ?? true))
        .toList();
    final mentions = MessageMentions.find(
      messages: unsettled.where(_isTranslation).toList(),
      analysisRoot: _analysisRoot,
      scannedPaths: scannedPaths,
    );
    final toProbe = unsettled.whereNot(mentions.unmentioned.contains).toList();
    await _fetch.semanticTokensOf(mentions.filesByType.values.flattened);
    final types = {for (final member in toProbe) member.containerKey};
    _log.info(
      'Looking up uses of ${plural(toProbe.length, 'member', 'members')} of private and unexported types, and of translations…',
    );
    final probed = await probeMembers(
      client: _client,
      sources: _sources,
      members: toProbe,
      filesByType: {
        for (final MapEntry(key: type, value: refs) in first.entries)
          if (types.contains(type.key))
            type.key: {
              type.path,
              for (final loc in refs) SourceIndex.pathOf(loc.uri),
            },
        ...mentions.filesByType,
      },
      concurrency: _concurrency,
    );
    final unusedMessages = {
      ...mentions.unmentioned,
      ...await messagesWithNamesakesOnly(
        client: _client,
        sources: _sources,
        messages: probed.rest.where(_isTranslation).toList(),
        mentions: mentions,
        concurrency: _concurrency,
      ),
    };
    final rest = probed.rest.whereNot(unusedMessages.contains).toList();
    final last = await _fetchAll(
      rest,
      totalFiles: rest.map((c) => c.path).toSet().length,
    );
    return (
      refsByCandidate: {
        ...first,
        ...probed.used,
        ...last,
        for (final message in unusedMessages) message: const <Location>[],
      },
      probed: probed.used.keys.toSet(),
    );
  }

  bool _isTranslation(Candidate candidate) => isTranslation(
    candidate,
    _fetch.options.translations,
    _fetch.options.globRootPath,
  );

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
