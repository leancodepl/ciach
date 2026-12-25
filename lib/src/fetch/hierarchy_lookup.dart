/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Finds the members that share a name with a member and that override it,
/// that it overrides, or that a subtype inherits along with it.
library;

import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:pro_lsp/pro_lsp.dart'
    show DocumentSymbol, Location, TypeHierarchyItem;

/// A member's name and whether it is a unary operator, because a class can
/// declare both `-()` and `-(other)`. A getter and a setter share a name.
final class MemberName {
  MemberName.of(DocumentSymbol member)
    : name = member.name,
      _isUnaryOperator = member.isUnaryOperator;

  final String name;
  final bool _isUnaryOperator;

  /// Returns the members with this name that [type] declares among the
  /// [symbols] of its file.
  Iterable<Location> declaredBy(Location type, List<DocumentSymbol> symbols) =>
      membersOf(
        type,
        symbols,
        (member) =>
            member.kind != .constructor &&
            member.name == name &&
            member.isUnaryOperator == _isUnaryOperator,
      );
}

/// Returns the names of the members of [type] that [test] accepts, among the
/// [symbols] of its file.
Iterable<Location> membersOf(
  Location type,
  List<DocumentSymbol> symbols,
  bool Function(DocumentSymbol member) test,
) =>
    symbolNamedAt(symbols, type.range.start)?.children
        ?.where(test)
        .map((member) => .new(uri: type.uri, range: member.selectionRange)) ??
    const [];

/// Finds the members of hierarchies, and caches the server's answers, which
/// several hierarchies need.
final class HierarchyLookup {
  HierarchyLookup(this._client);

  final LspClient _client;

  late final _subtypes = CachedMap<Location, Future<List<Location>>>(
    (type) => _client.implementations(.parse(type.uri), type.range.start),
  );

  /// Returns the subtypes of [type], the direct and the indirect ones.
  Future<List<Location>> subtypesOf(Location type) => _subtypes[type];

  /// Every supertype of each type, the direct and the indirect ones.
  late final _supertypes = CachedMap<Location, Future<Set<Location>>>(
    (type) async =>
        await (await _client.typeHierarchyItems(
          .parse(type.uri),
          type.range.start,
        )).firstOrNull?.let(_supertypeLocations) ??
        const {},
  );

  Future<Set<Location>> _supertypeLocations(TypeHierarchyItem type) async => {
    for (final item in await _client.allSupertypes(type))
      .new(uri: item.uri, range: item.selectionRange),
  };

  /// Returns the members named [name] that [member] overrides and that
  /// override it, and those that a subtype of its type inherits along with
  /// it, as `Both` inherits both `+` in
  /// `abstract class Both implements Left, Right {}`. A member of an extension
  /// has none.
  Future<List<Location>> relatedTo(Location member, MemberName name) async {
    final type = await _typeDeclaring(member);
    if (type == null) {
      return const [];
    }
    return [
      ...await _membersInSupertypes(type, name),
      for (final subtype in await _subtypes[type]) ...[
        ...await _declaredMembers(subtype, name),
        ...await _membersInSupertypes(subtype, name),
      ],
    ];
  }

  /// Returns the members named [name] that [member] overrides.
  Future<List<Location>> overriddenBy(Location member, MemberName name) async {
    final type = await _typeDeclaring(member);
    if (type == null) {
      return const [];
    }
    return await _membersInSupertypes(type, name);
  }

  /// Returns the type that declares [member].
  Future<Location?> _typeDeclaring(Location member) async {
    final symbols = await _client.documentSymbol(.parse(member.uri));
    final type = symbolCovering(symbols, member.range.start);
    if (type == null) {
      return null;
    }
    return .new(uri: member.uri, range: type.selectionRange);
  }

  /// Returns the members named [name] that a subtype of [type] inherits along
  /// with the member of [type] from another type, as `Both` inherits
  /// `Left.method` along with `Right.method` in
  /// `class Both extends Right implements Left {}`.
  ///
  /// The reference search of a member already covers the members that it
  /// overrides and that override it, so the supertypes and subtypes of [type]
  /// are left out.
  Future<Set<Location>> inheritedAlongWith(
    Location type,
    MemberName name,
  ) async {
    final subtypes = await _subtypes[type];
    if (subtypes.isEmpty) {
      return const {};
    }
    final hierarchy = {type, ...subtypes, ...await _supertypes[type]};
    return {
      for (final subtype in subtypes)
        for (final other in await _supertypes[subtype])
          if (!hierarchy.contains(other))
            ...await _declaredMembers(other, name),
    };
  }

  /// Returns the members named [name] that the supertypes of [type] declare,
  /// the direct and the indirect ones.
  Future<List<Location>> _membersInSupertypes(
    Location type,
    MemberName name,
  ) async => [
    for (final supertype in await _supertypes[type])
      ...await _declaredMembers(supertype, name),
  ];

  /// Returns the members named [name] that [type] declares.
  Future<Iterable<Location>> _declaredMembers(
    Location type,
    MemberName name,
  ) async =>
      name.declaredBy(type, await _client.documentSymbol(.parse(type.uri)));
}
