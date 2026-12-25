/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Merges the operators that can take over each other's uses because an
/// extension declares one of them.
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
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/fetch/operator_hierarchies.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol, Location;

/// Merges the hierarchies whose operators can take over each other's uses.
final class ExtensionOperators {
  ExtensionOperators(
    this._client,
    this._sources,
    this._lookup, {
    required this.analysisRoot,
  });

  final LspClient _client;
  final SourceIndex _sources;
  final HierarchyLookup _lookup;
  final String analysisRoot;

  /// Returns [hierarchies] with those merged that share a name and a type with
  /// an operator that an extension in [paths] declares. That operator joins
  /// the merged hierarchy.
  Future<List<OperatorHierarchy>> mergedInto(
    List<OperatorHierarchy> hierarchies, {
    required Iterable<String> paths,
    required int concurrency,
  }) async {
    if (hierarchies.isEmpty) {
      return const [];
    }
    final byName = hierarchies.groupListsBy((hierarchy) => hierarchy.name);
    final inFiles = await mapPooled(
      paths.where((path) {
        final content = _sources.content(path);
        return content.contains('extension') && content.contains('operator');
      }).toList(),
      concurrency,
      (path) => _declaredIn(path, byName.keys.toSet()),
    );
    final inExtensions = inFiles.flattened.groupListsBy((o) => o.name);
    return [
      for (final MapEntry(key: name, value: sameName) in byName.entries)
        if (inExtensions[name] case final operators?)
          ...await _merged(sameName, operators)
        else
          ...sameName,
    ];
  }

  /// Merges [hierarchies] and [operators], which have the same name, where a
  /// value can have the types that declare two of them.
  Future<List<OperatorHierarchy>> _merged(
    List<OperatorHierarchy> hierarchies,
    List<_ExtensionOperator> operators,
  ) async {
    final locations = {for (final operator in operators) operator.location};
    var groups = <_Group>[
      for (final hierarchy in hierarchies)
        if (!locations.containsAll(hierarchy.members))
          (
            members: hierarchy.members,
            candidates: hierarchy.candidates,
            types: await _typesDeclaring(hierarchy.members),
          ),
    ];
    final candidateAt = {
      for (final hierarchy in hierarchies)
        hierarchy.members.first: hierarchy.candidates,
    };
    for (final (name: _, :location, :types) in operators) {
      final _Group group = (
        members: {location},
        candidates: candidateAt[location] ?? const [],
        types: types,
      );
      bool overlaps(_Group other) => _overlap(other.types, types);
      groups = [
        ...groups.whereNot(overlaps),
        groups.where(overlaps).fold(group, _union),
      ];
    }
    return [
      for (final (:members, :candidates, types: _) in groups)
        if (candidates.isNotEmpty) .new(members, candidates),
    ];
  }

  /// Returns the operators with one of [names] that the extensions in the file
  /// at [path] declare.
  Future<List<_ExtensionOperator>> _declaredIn(
    String path,
    Set<MemberName> names,
  ) async {
    final uri = File(path).uri;
    // The file must be open to get an outline.
    _client.ensureOpen(uri, _sources.content(path));
    final extensions = {
      for (final outline in (await _client.outline(uri)).children)
        if (outline.element.kind == .extension) outline.element.range,
    };
    final declared = <_ExtensionOperator>[];
    for (final symbol in await _client.documentSymbol(uri)) {
      final operators = symbol.children?.where(
        (member) => member.isOperator && names.contains(MemberName.of(member)),
      );
      if (operators != null &&
          operators.isNotEmpty &&
          extensions.contains(symbol.selectionRange)) {
        final types = await _typesExtendedBy(symbol, path);
        declared.addAll([
          for (final operator in operators)
            (
              name: MemberName.of(operator),
              location: .new(
                uri: uri.toString(),
                range: operator.selectionRange,
              ),
              types: types,
            ),
        ]);
      }
    }
    return declared;
  }

  /// Returns the types that declare [members].
  Future<_ReceiverTypes> _typesDeclaring(Set<Location> members) async {
    final types = [
      for (final member in members)
        if (await _lookup.typeDeclaring(member) case final type?)
          await _receiverTypes(type),
    ];
    return types.reduce((a, b) => a.union(b));
  }

  /// Returns the class that [extension] in the file at [path] extends,
  /// or `null` when it may extend a value of any type.
  Future<_ReceiverTypes?> _typesExtendedBy(
    DocumentSymbol extension,
    String path,
  ) async {
    final tokens = await _sources.semanticTokensOf(_client, path);
    final keyword = tokens
        .between(extension.range.start, extension.range.end)
        .firstWhereOrNull((token) => token.isKeywordNamed('on'));
    if (keyword == null) {
      return null;
    }
    final content = _sources.content(path);
    final start = _sources.offsetOf(path, keyword.start)! + keyword.text.length;
    if (!_isClass.hasMatch(
      content.substring(start, content.indexOf('{', start)),
    )) {
      return null;
    }
    final items = await _client.typeHierarchyItems(
      File(path).uri,
      _sources.positionOf(path, nextNonWhitespace(content, start)!),
    );
    return switch (items.firstOrNull) {
      final item?
          when !_classesWithUnlistedTypes.contains(
            item.name.withoutTypeArguments,
          ) =>
        await _receiverTypes(.new(uri: item.uri, range: item.selectionRange)),
      _ => null,
    };
  }

  Future<_ReceiverTypes> _receiverTypes(Location type) async {
    final path = SourceIndex.filePathOf(type.uri);
    final isOutside = path == null || !analysisRootContains(analysisRoot, path);
    // The server doesn't list every subtype of a class outside the analysis
    // root: Dart 3.10 lists none for `Set`.
    final receivers = {type, if (!isOutside) ...await _lookup.subtypesOf(type)};
    final supertypes = await Future.wait(receivers.map(_lookup.supertypesOf));
    return .new(
      {type},
      {...receivers, ...supertypes.flattened},
      isOutside: isOutside,
    );
  }
}

/// The types that declare operators, or that extensions with operators extend.
final class _ReceiverTypes {
  const _ReceiverTypes(
    this._types,
    this._typesOfSubtypes, {
    required this.isOutside,
  });

  final Set<Location> _types;

  /// The types that a value of one of [_types] can also have: their known
  /// subtypes and every supertype of those.
  final Set<Location> _typesOfSubtypes;

  /// Whether one of [_types] is outside the analysis root, so that a value can
  /// have subtypes of it that aren't in [_typesOfSubtypes].
  final bool isOutside;

  /// Whether a value can have one of these types and one of [other].
  bool overlaps(_ReceiverTypes other) =>
      isOutside && other.isOutside ||
      _types.any(other._typesOfSubtypes.contains) ||
      other._types.any(_typesOfSubtypes.contains);

  _ReceiverTypes union(_ReceiverTypes other) => .new(
    {..._types, ...other._types},
    {..._typesOfSubtypes, ...other._typesOfSubtypes},
    isOutside: isOutside || other.isOutside,
  );
}

/// Matches a class name or an alias, with type arguments and a `?` or without
/// them, between the `on` and the `{` of an extension. The server has no
/// request for the extended type. A type that this doesn't match, such as a
/// record, counts as any type.
final _isClass = RegExp(r'^\s+\w+(<[\w\s,<>?]*>)?\??\s*$');

/// The classes whose hierarchy the server doesn't list in full: `int` is a
/// subtype of `FutureOr<int>`, a function type is one of `Function`, `Null` is
/// one of every nullable type, and Dart 3.10 lists no enum for `Enum`.
const _classesWithUnlistedTypes = {
  'Enum',
  'Function',
  'FutureOr',
  'Null',
  'Object',
  'Record',
};

/// An operator that an extension declares. A value of one of `types` can use
/// it, or a value of any type when they are `null`.
typedef _ExtensionOperator = ({
  MemberName name,
  Location location,
  _ReceiverTypes? types,
});

/// Operators with one name that can take over each other's uses. `null` for
/// `types` stands for every type.
typedef _Group = ({
  Set<Location> members,
  List<Candidate> candidates,
  _ReceiverTypes? types,
});

bool _overlap(_ReceiverTypes? a, _ReceiverTypes? b) =>
    a == null || b == null || a.overlaps(b);

_Group _union(_Group a, _Group b) => (
  members: {...a.members, ...b.members},
  candidates: [...a.candidates, ...b.candidates],
  types: switch ((a.types, b.types)) {
    (final a?, final b?) => a.union(b),
    _ => null,
  },
);
