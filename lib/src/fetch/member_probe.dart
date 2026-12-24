import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/field_references.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The members that a lookup finds used, with the uses that it found of each
/// one, and the rest.
typedef ProbedMembers = ({
  List<Candidate> used,
  List<List<Location>> refs,
  List<Candidate> rest,
});

/// Splits [members] into those that a definition lookup finds used, with the
/// uses that it found, and the rest. [filesByType] holds the files that name
/// each type, where the uses of its members are looked for.
///
/// The lookup of a member stops at its first use. A use that only sets a field
/// doesn't stop it, which saves fetching the full references of the field to
/// check whether anything reads it.
Future<ProbedMembers> probeMembers({
  required LspClient client,
  required SourceIndex sources,
  required List<Candidate> members,
  required Map<DeclKey, Set<String>> filesByType,
  required int concurrency,
}) async {
  final files = {
    for (final member in members) ...?filesByType[member.containerKey],
  };
  await _cacheSemanticTokens(client, sources, files, concurrency);
  final mentionsByFile = _mentionsByFile(
    sources,
    files,
    names: {for (final member in members) ..._spellings(member)},
  );
  final definitions = CachedMap<Location, Future<List<Location>>>((
    mention,
  ) async {
    try {
      return await client.definition(.parse(mention.uri), mention.range.start);
    } on LspRequestException {
      // A name that the server can't resolve proves no use.
      return const [];
    }
  });
  final uses = await mapPooled(members, concurrency, (member) async {
    // The files are unknown when the type itself isn't checked, for example
    // because of `--kinds`.
    final mentions = _mentionsOf(
      member,
      filesByType[member.containerKey] ?? const {},
      mentionsByFile,
    );
    final isField = member.reportedKind == .field;
    bool maySet(Location mention) =>
        isField && sources.maySetOrCopyField(mention);
    Future<bool> isNameOfMember(Location at) async =>
        (await definitions[at]).any(member.isNamedAt);
    Future<bool> isUse(Location mention) async {
      if (await isNameOfMember(mention)) {
        return true;
      }
      if (maySet(mention)) {
        // The argument name in `A(x: 1)` resolves to the parameter `this.x`,
        // which sets the field.
        for (final parameter in await definitions[mention]) {
          if (mentions.contains(parameter) && await isNameOfMember(parameter)) {
            return true;
          }
        }
      }
      return false;
    }

    final uses = <Location>[];
    for (final mention in [
      ...mentions.whereNot(maySet),
      ...mentions.where(maySet),
    ]) {
      if (await isUse(mention)) {
        uses.add(mention);
        if (!maySet(mention)) {
          break;
        }
      }
    }
    return uses;
  });

  final used = <Candidate>[];
  final refs = <List<Location>>[];
  final rest = <Candidate>[];
  for (final (i, member) in members.indexed) {
    if (uses[i].isEmpty) {
      rest.add(member);
    } else {
      used.add(member);
      refs.add(uses[i]);
    }
  }
  return (used: used, refs: refs, rest: rest);
}

Future<void> _cacheSemanticTokens(
  LspClient client,
  SourceIndex sources,
  Set<String> files,
  int concurrency,
) => mapPooled(
  files.whereNot(sources.hasSemanticTokens).toList(),
  concurrency,
  (path) => sources.semanticTokensOf(client, path),
);

/// Where each of [names] is written in code, per file, from the server's
/// tokens.
Map<String, Map<String, List<Location>>> _mentionsByFile(
  SourceIndex sources,
  Set<String> files, {
  required Set<String> names,
}) {
  final mentionsByFile = <String, Map<String, List<Location>>>{};
  for (final path in files) {
    final uri = '${File(path).uri}';
    final mentions = mentionsByFile[path] = {};
    for (final token in sources.semanticTokens(path)!) {
      if (!names.contains(token.text) || sources.isDocLine(path, token.line)) {
        continue;
      }
      (mentions[token.text] ??= []).add(
        .new(
          uri: uri,
          range: .new(
            start: token.start,
            end: .new(line: token.line, character: token.end),
          ),
        ),
      );
    }
  }
  return mentionsByFile;
}

/// [member]'s name written in [files], outside its own declaration.
List<Location> _mentionsOf(
  Candidate member,
  Set<String> files,
  Map<String, Map<String, List<Location>>> mentionsByFile,
) => [
  for (final path in files)
    for (final spelling in _spellings(member))
      if (mentionsByFile[path]![spelling] case final mentions?)
        for (final mention in mentions)
          if (path != member.path ||
              !member.outline.range.contains(mention.range.start))
            mention,
];

/// How a use of [member] is spelled: an unnamed constructor by its class
/// name, or by `new` in `.new()` and `Class.new`.
List<String> _spellings(Candidate member) =>
    switch (member.symbol.declarationName(member.container)) {
      'new' => [member.container!, 'new'],
      final name => [name],
    };
