/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/fetch/member_probe.dart';
import 'package:ciach/src/fetch/reachable_types.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/fetch/translation_references.dart';
import 'package:ciach/src/lsp/exceptions.dart';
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
  /// references. The server knows the outlines of [openedPaths] only.
  Future<FetchedCandidates> of(
    ExposedTypes exposedTypes,
    List<Candidate> collected, {
    required Set<String> scannedPaths,
    required Set<String> openedPaths,
    required int totalFiles,
  }) async {
    // The messages and the members wait for the references of their types.
    final messages = collected
        .where((c) => c.isUsedThroughType && _fetch.options.isTranslation(c))
        .toSet();
    final members = collected
        .whereNot(messages.contains)
        .where(
          (c) =>
              c.isUsedThroughType && (_publicApi != null || c.isInPrivateType),
        )
        .toSet();
    final first = await _fetch.referencesWithTokensOf(
      collected.whereNot(members.contains).whereNot(messages.contains).toList(),
      totalFiles: totalFiles,
    );
    if (members.isEmpty && messages.isEmpty) {
      return .new(first);
    }

    final ReachableTypes? reachable;
    if (_publicApi case final api?) {
      final translationFiles = {
        for (final template in {for (final message in messages) message.path})
          ...generatedWith(template),
      }.intersection(openedPaths);
      reachable = await .find(
        exposedTypes: exposedTypes,
        sources: _sources,
        scannedPaths: scannedPaths.union(translationFiles),
        openedPaths: openedPaths,
        api: api,
        refsByCandidate: {...first, ...await _declarationsIn(translationFiles)},
      );
    } else {
      reachable = null;
    }
    final ofMembers = await _ofMembers(
      members
          .where(
            (m) => m.isInPrivateType || (reachable?.isInternal(m) ?? false),
          )
          .toList(),
      refsByType: first,
    );
    final ofMessages =
        await TranslationReferences(
          hierarchies: .new(_client),
          sources: _sources,
          fetch: _fetch,
          analysisRoot: _analysisRoot,
          concurrency: _concurrency,
        ).of(
          // Without a public API, no other package can use a message.
          messages.where((m) => reachable?.isInternal(m) ?? true).toList(),
          scannedPaths: scannedPaths,
        );
    return .new(
      {...first, ...ofMembers.refsByCandidate, ...ofMessages.refsByCandidate},
      probed: {...ofMembers.probed, ...ofMessages.probed},
    );
  }

  /// Returns the top-level declarations in [files] with their references, or
  /// nothing when the server fails to answer for one of them.
  Future<Map<Candidate, List<Location>>> _declarationsIn(
    Set<String> files,
  ) async {
    final List<Candidate> declarations;
    try {
      declarations = [
        for (final path in files)
          for (final node in (await _client.outline(File(path).uri)).children)
            Candidate(path: path, symbol: node.symbol, outline: node),
      ];
    } on LspRequestException {
      return const {};
    }
    final refs = await _fetch.referencesWithTokensOf(
      declarations,
      totalFiles: files.length,
    );
    return refs.length == declarations.length ? refs : const {};
  }

  /// Returns the references of [unsettled], the members that no other package
  /// can use. [refsByType] holds the references of their types.
  Future<FetchedCandidates> _ofMembers(
    List<Candidate> unsettled, {
    required Map<Candidate, List<Location>> refsByType,
  }) async {
    if (unsettled.isEmpty) {
      return .empty;
    }
    final types = {for (final member in unsettled) member.containerKey};
    _log.info(
      'Looking up uses of ${plural(unsettled.length, 'member', 'members')} of private and unexported types…',
    );
    final probed = await probeMembers(
      definitions: _fetch.definitions,
      sources: _sources,
      members: unsettled,
      filesByType: {
        for (final MapEntry(key: type, value: refs) in refsByType.entries)
          if (types.contains(type.key))
            type.key: {
              type.path,
              for (final loc in refs) SourceIndex.pathOf(loc.uri),
            },
      },
      concurrency: _concurrency,
    );
    final last = await _fetch.referencesWithTokensOf(
      probed.rest,
      totalFiles: probed.rest.map((c) => c.path).toSet().length,
    );
    return .new({...probed.used, ...last}, probed: probed.used.keys.toSet());
  }
}
