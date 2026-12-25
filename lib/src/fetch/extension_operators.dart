/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Merges the override hierarchies of operators that can take over each
/// other's uses because an extension declares one of them.
library;

import 'dart:io';

import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/override_hierarchies.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Returns [hierarchies] with those that have the same name merged, together
/// with the operators of that name in extensions, when an extension in [paths]
/// declares one.
///
/// When code can use two operators with one name and the first is gone, the
/// expression uses the second without an error:
///
/// ```dart
/// extension A on Iterable<int> { int operator +(int other) => 1; }
/// extension B on Set<int> { int operator +(int other) => 2; }
///
/// final sum = {1} + 2; // Uses `B.+`, and `A.+` once `B.+` is gone.
/// ```
Future<List<OverrideHierarchy>> mergedByExtensionOperators(
  LspClient client,
  SourceIndex sources,
  List<OverrideHierarchy> hierarchies, {
  required Iterable<String> paths,
  required int concurrency,
}) async {
  if (hierarchies.isEmpty) {
    return const [];
  }
  final inFiles = await mapPooled(
    paths.where((path) {
      final content = sources.content(path);
      return content.contains('extension') && content.contains('operator');
    }).toList(),
    concurrency,
    (path) => _extensionOperators(client, sources, path),
  );
  final inExtensions = inFiles.flattened.groupListsBy((o) => o.name);
  return [
    for (final MapEntry(key: name, value: sameName)
        in hierarchies
            .groupListsBy(
              (hierarchy) => MemberName.of(hierarchy.candidates.first.symbol),
            )
            .entries)
      if (inExtensions[name] case final operators?)
        .new(
          {
            for (final hierarchy in sameName) ...hierarchy.members,
            for (final operator in operators) operator.location,
          },
          [for (final hierarchy in sameName) ...hierarchy.candidates],
        )
      else
        ...sameName,
  ];
}

/// Returns the operators that the extensions in the file at [path] declare.
Future<List<({MemberName name, Location location})>> _extensionOperators(
  LspClient client,
  SourceIndex sources,
  String path,
) async {
  final uri = File(path).uri;
  // The file must be open to get an outline.
  client.ensureOpen(uri, sources.content(path));
  final extensions = {
    for (final outline in (await client.outline(uri)).children)
      if (outline.element.kind == .extension) outline.element.range,
  };
  return [
    for (final symbol in await client.documentSymbol(uri))
      if (symbol.children case final members?
          when extensions.contains(symbol.selectionRange))
        for (final member in members)
          if (member.isOperator)
            (
              name: .of(member),
              location: .new(uri: uri.toString(), range: member.selectionRange),
            ),
  ];
}
