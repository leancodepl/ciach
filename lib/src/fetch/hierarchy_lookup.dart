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

  @override
  bool operator ==(Object other) =>
      other is MemberName &&
      other.name == name &&
      other._isUnaryOperator == _isUnaryOperator;

  @override
  int get hashCode => Object.hash(name, _isUnaryOperator);

  /// Returns the members with this name that [type] declares among the
  /// [symbols] of its file.
  Iterable<Location> declaredBy(Location type, List<DocumentSymbol> symbols) =>
      membersOf(
        type,
        symbols,
        (member) =>
            member.kind != .constructor && MemberName.of(member) == this,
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

  /// Every supertype of each type, the direct and the indirect ones, or `null`
  /// for the name of a mixin application class such as `class A = B with M;`,
  /// which the server doesn't resolve.
  late final _supertypes = CachedMap<Location, Future<Set<Location>?>>(
    (type) async =>
        await (await _itemsAt(type)).firstOrNull?.let(_supertypeLocations),
  );

  /// Every supertype of each subtype of each type. It has the mixin application
  /// classes too, because the server returns them as subtypes.
  late final _supertypesOfSubtypes =
      CachedMap<Location, Future<Map<Location, Set<Location>>>>((type) async {
        final supertypes = <Location, Set<Location>>{};
        final pending = [...await _itemsAt(type)];
        while (pending.isNotEmpty) {
          for (final subtype in await _client.subtypes(pending.removeLast())) {
            if (!supertypes.containsKey(subtype.location)) {
              supertypes[subtype.location] = await _supertypeLocations(subtype);
              pending.add(subtype);
            }
          }
        }
        return supertypes;
      });

  Future<List<TypeHierarchyItem>> _itemsAt(Location type) =>
      _client.typeHierarchyItems(.parse(type.uri), type.range.start);

  Future<Set<Location>> _supertypeLocations(TypeHierarchyItem type) async => {
    for (final item in await _client.allSupertypes(type)) item.location,
  };

  /// Returns every supertype of [subtype], a subtype of [type], or `null` when
  /// the server doesn't return them.
  Future<Set<Location>?> _supertypesOf(
    Location subtype, {
    required Location type,
  }) async =>
      await _supertypes[subtype] ??
      (await _supertypesOfSubtypes[type])[subtype];

  /// Returns the members named [name] that [member] overrides and that
  /// override it, and those that a subtype of its type inherits along with
  /// it, as `Both` inherits both `+` in
  /// `abstract class Both implements Left, Right {}`. A member of an extension
  /// has none. Returns `null` when the supertypes of a subtype are unknown.
  Future<List<Location>?> relatedTo(Location member, MemberName name) async {
    final type = await _typeDeclaring(member);
    if (type == null) {
      return const [];
    }
    final related = await _membersIn(await _supertypes[type] ?? const {}, name);
    for (final subtype in await _subtypes[type]) {
      final supertypes = await _supertypesOf(subtype, type: type);
      if (supertypes == null) {
        return null;
      }
      related
        ..addAll(await _declaredMembers(subtype, name))
        ..addAll(await _membersIn(supertypes, name));
    }
    return related;
  }

  /// Returns the members named [name] that [member] overrides.
  Future<List<Location>> overriddenBy(Location member, MemberName name) async {
    final type = await _typeDeclaring(member);
    if (type == null) {
      return const [];
    }
    return await _membersIn(await _supertypes[type] ?? const {}, name);
  }

  /// One of the members that each member overrides, or `null` when it overrides
  /// none.
  late final _overridden = CachedMap<Location, Future<Location?>>(
    (member) => _client.superOf(.parse(member.uri), member.range.start),
  );

  /// Whether [member] overrides a member that [type] declares or inherits.
  Future<bool> overridesMemberOf(
    Location type, {
    required Location member,
  }) async {
    // Most members override nothing, and finding every supertype is slow.
    if (await _overridden[member] == null) {
      return false;
    }
    final declaring = await _typeDeclaring(member);
    return declaring != null &&
        ((await _supertypes[declaring])?.contains(type) ?? false);
  }

  /// Whether the type that the code at [name] refers to, also by an alias, is
  /// [type] or a subtype of it. Returns `null` when the server doesn't find it.
  Future<bool?> isSubtypeAt(Location name, {required Location type}) async {
    final found = (await _itemsAt(name)).firstOrNull;
    if (found == null) {
      return null;
    }
    return found.location == type ||
        (await _supertypeLocations(found)).contains(type);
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
  /// are left out. Returns `null` when the supertypes of a subtype are unknown.
  Future<Set<Location>?> inheritedAlongWith(
    Location type,
    MemberName name,
  ) async {
    final subtypes = await _subtypes[type];
    if (subtypes.isEmpty) {
      return const {};
    }
    final hierarchy = {type, ...subtypes, ...?await _supertypes[type]};
    final members = <Location>{};
    for (final subtype in subtypes) {
      final supertypes = await _supertypesOf(subtype, type: type);
      if (supertypes == null) {
        return null;
      }
      members.addAll(await _membersIn(supertypes.difference(hierarchy), name));
    }
    return members;
  }

  /// Returns the members named [name] that [types] declare.
  Future<List<Location>> _membersIn(
    Set<Location> types,
    MemberName name,
  ) async => [for (final type in types) ...await _declaredMembers(type, name)];

  /// Returns the members named [name] that [type] declares.
  Future<Iterable<Location>> _declaredMembers(
    Location type,
    MemberName name,
  ) async =>
      name.declaredBy(type, await _client.documentSymbol(.parse(type.uri)));
}

extension on TypeHierarchyItem {
  /// The location of the type's name.
  Location get location => .new(uri: uri, range: selectionRange);
}
