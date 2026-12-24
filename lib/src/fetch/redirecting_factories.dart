/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Finds what redirecting factories, such as `factory Shape() = Circle;`, use.
///
/// The reference search of the analysis server skips a file that names
/// `Circle` only there, so `Circle` and its constructor would look unused.
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

/// The position of a declaration's name.
typedef DeclarationPosition = ({String path, Position name});

/// A `factory` constructor in the file at `path`, redirecting or not.
typedef FactoryConstructor = ({String path, Outline outline});

const _unresolvedTarget =
    'Could not resolve the target of a redirecting factory; check findings before removing.';

/// Returns the factory constructors in the files opened for this run, and
/// fetches the tokens of their files.
Future<List<FactoryConstructor>> factoryConstructors(
  LspClient client,
  SourceIndex sources,
  int concurrency,
) async {
  // Only saves requests: the tokens then tell a keyword from other text.
  final paths = sources.scannedPaths
      .where((path) => sources.content(path).contains('factory'))
      .toList();
  final perFile = await mapPooled(paths, concurrency, (path) async {
    await sources.semanticTokensOf(client, path);
    try {
      final outline = await client.outline(File(path).uri);
      return [
        for (final node in outline.descendants)
          if (sources.lastTokenOfFactory(path, node) != null)
            (path: path, outline: node),
      ];
    } on LspRequestException catch (e) {
      recordProblem(_unresolvedTarget, e, path: path);
      return const <FactoryConstructor>[];
    }
  });
  return perFile.flattened.toList();
}

/// Returns the places where the redirecting ones among [factories] name each
/// class, constructor and type alias, by the position of its declaration. The
/// selection ranges at the last tokens of [factories] must be cached.
/// [candidates] holds the type aliases to look for.
Future<Map<DeclarationPosition, List<Location>>> redirectUses(
  LspClient client,
  SourceIndex sources, {
  required List<FactoryConstructor> factories,
  required List<Candidate> candidates,
  required int concurrency,
}) async {
  final aliases = candidates
      .where((candidate) => candidate.isTypeAlias)
      .groupListsBy((alias) => alias.symbol.name);
  final names = [
    for (final (:path, :outline) in factories)
      if (sources.redirectTargetOf(path, outline) case final target?)
        for (final token
            in sources
                    .semanticTokens(path)
                    ?.between(target.start, target.end)
                    .whereNot((token) => token.isKeyword) ??
                const <SemanticToken>[])
          (path: path, token: token),
  ];
  final declarations = await mapPooled(names, concurrency, (name) async {
    final (:path, :token) = name;
    try {
      return [
        for (final location in await client.definition(
          File(path).uri,
          token.start,
        )) ...[
          ..._declarationsAt(client, location),
          // The server looks through a type alias, so the name of what it
          // answers with differs from the alias.
          if (sources.textOf(SourceIndex.pathOf(location.uri), location.range)
              case final text when text != token.text)
            for (final alias in aliases[token.text] ?? const <Candidate>[])
              (path: alias.path, name: alias.symbol.selectionRange.start),
        ],
      ];
    } on LspRequestException catch (e) {
      recordProblem(
        _unresolvedTarget,
        e,
        path: path,
        position: token.start,
        name: token.text,
      );
      return const <DeclarationPosition>[];
    }
  });
  final uses = <DeclarationPosition, List<Location>>{};
  for (final (i, (:path, :token)) in names.indexed) {
    for (final declaration in declarations[i]) {
      uses
          .putIfAbsent(declaration, () => [])
          .add(
            .new(
              uri: File(path).uri.toString(),
              range: .new(
                start: token.start,
                end: .new(line: token.line, character: token.end),
              ),
            ),
          );
    }
  }
  return uses;
}

/// The declaration named at [location], and the type that it belongs to when it
/// is a constructor.
Iterable<DeclarationPosition> _declarationsAt(
  LspClient client,
  Location location,
) sync* {
  final path = SourceIndex.pathOf(location.uri);
  final start = location.range.start;
  yield (path: path, name: start);
  if (client.cachedOutline(.parse(location.uri))?.namedAt(start) case (
    node: Outline(element: OutlineElement(kind: .constructor)),
    parent: Outline(element: OutlineElement(range: final type?)),
  )) {
    yield (path: path, name: type.start);
  }
}
