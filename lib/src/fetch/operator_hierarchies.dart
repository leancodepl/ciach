/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Collects the override hierarchy of each operator: the operator, the
/// operators that it overrides and the operators that override it.
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// One override hierarchy: operators that override each other. A hierarchy
/// that [mergedByExtensionOperators] merged has every operator with its name.
final class OperatorHierarchy {
  OperatorHierarchy(this.members, this.candidates);

  /// The location of each member's name, such as `+` in `operator +`.
  final Set<Location> members;

  /// The members that ciach checks.
  final List<Candidate> candidates;

  /// The name of every member, such as `+` or `[]=`.
  MemberName get name => .of(candidates.first.symbol);
}

/// Returns the override hierarchies of [operators] that lie inside
/// [analysisRoot]. Two operators that override each other share one.
///
/// `==` is always left out, because every `==` overrides `Object.==`.
Future<List<OperatorHierarchy>> operatorHierarchies(
  LspClient client,
  List<Candidate> operators, {
  required String analysisRoot,
  required int concurrency,
}) async {
  final lookup = HierarchyLookup(client);
  // Skipping `==` here saves the requests that would only reach `Object.==`.
  final lookedUp = operators.where((o) => o.symbol.name != '==').toList();
  final membersOf = await mapPooled(
    lookedUp,
    concurrency,
    (operator) => _membersOf(lookup, operator, analysisRoot),
  );
  final hierarchyOf = <Location, OperatorHierarchy>{};
  for (final (i, members) in membersOf.indexed) {
    if (members == null) {
      continue;
    }
    // The lookups of two operators in one hierarchy can return different
    // members, so hierarchies that share a member are merged.
    final overlapping = {for (final member in members) ?hierarchyOf[member]};
    final merged = OperatorHierarchy(
      {...members, for (final hierarchy in overlapping) ...hierarchy.members},
      [
        for (final hierarchy in overlapping) ...hierarchy.candidates,
        lookedUp[i],
      ],
    );
    for (final member in merged.members) {
      hierarchyOf[member] = merged;
    }
  }
  return hierarchyOf.values.toSet().toList();
}

/// Returns [operator] and the other members of its hierarchy, or `null` when
/// one of them is outside the analysis root, such as `Object.==`.
Future<Set<Location>?> _membersOf(
  HierarchyLookup lookup,
  Candidate operator,
  String analysisRoot,
) async {
  final name = MemberName.of(operator.symbol);
  final start = Location(
    uri: operator.uri.toString(),
    range: operator.symbol.selectionRange,
  );
  final members = {start};
  // An operator of an extension overrides nothing. For an unnamed extension,
  // the lookup would return the hierarchy of the extended type, which can hold
  // every class.
  if (operator.isInExtension) {
    return members;
  }
  final pending = [start];
  while (pending.isNotEmpty) {
    final member = pending.removeLast();
    for (final location in await lookup.relatedTo(member, name)) {
      final path = SourceIndex.filePathOf(location.uri);
      if (path == null || !analysisRootContains(analysisRoot, path)) {
        return null;
      }
      if (members.add(location)) {
        pending.add(location);
      }
    }
  }
  return members;
}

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
Future<List<OperatorHierarchy>> mergedByExtensionOperators(
  LspClient client,
  SourceIndex sources,
  List<OperatorHierarchy> hierarchies, {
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
        in hierarchies.groupListsBy((hierarchy) => hierarchy.name).entries)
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
