/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/member_probe.dart';
import 'package:ciach/src/fetch/message_mentions.dart';
import 'package:ciach/src/fetch/message_namesakes.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

/// Finds the references of the messages of `gen-l10n`.
///
/// There can be thousands of messages, each with an override for every locale,
/// which makes their references slow to find. So the messages are first looked
/// up by their names, and only those that this doesn't settle get the server's
/// full references.
final class TranslationReferences {
  TranslationReferences({
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required String analysisRoot,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _analysisRoot = analysisRoot,
       _concurrency = concurrency;

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final String _analysisRoot;
  final int _concurrency;

  /// Returns the references of [messages], without the messages whose
  /// references the server failed to find.
  Future<FetchedCandidates> of(
    List<Candidate> messages, {
    required Set<String> scannedPaths,
  }) async {
    if (messages.isEmpty) {
      return (
        refsByCandidate: const <Candidate, List<Location>>{},
        probed: const <Candidate>{},
      );
    }
    _log.info(
      'Looking up uses of ${plural(messages.length, 'translation', 'translations')}…',
    );
    final mentions = MessageMentions.find(
      messages: messages,
      analysisRoot: _analysisRoot,
      scannedPaths: scannedPaths,
    );
    await _fetch.semanticTokensOf(mentions.filesByType.values.flattened);
    final probed = await probeMembers(
      definitions: _fetch.definitions,
      sources: _sources,
      members: messages.whereNot(mentions.unmentioned.contains).toList(),
      filesByType: mentions.filesByType,
      concurrency: _concurrency,
    );
    final unused = {
      ...mentions.unmentioned,
      ...await messagesWithNamesakesOnly(
        definitions: _fetch.definitions,
        sources: _sources,
        messages: probed.rest,
        mentions: mentions,
        concurrency: _concurrency,
      ),
    };
    final rest = probed.rest.whereNot(unused.contains).toList();
    return (
      refsByCandidate: {
        ...probed.used,
        for (final message in unused) message: const <Location>[],
        ...await _fetch.referencesWithTokensOf(
          rest,
          totalFiles: rest.map((message) => message.path).toSet().length,
        ),
      },
      probed: probed.used.keys.toSet(),
    );
  }
}
