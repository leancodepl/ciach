/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Finds the uses of a member through the members of other types that a
/// subtype inherits along with it. In
/// `class Both extends Right implements Left {}`, a call through `Left` can
/// run `Right.method`, but the reference search of `Right.method` doesn't
/// return it.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol, Location;

final _log = Logger('ciach.inherited_member_uses');

const _lookupFailed =
    'Could not look up the classes that inherit this member; kept.';

/// Returns the uses of the members that a subtype inherits along with each of
/// [members], which belong to classes and mixins.
///
/// A member is left out when a request fails, and when one of those members
/// isn't [isChecked], such as `FormatException.message` from the SDK. ciach
/// doesn't remove that member, so a class may still need the member from
/// [members] to implement it.
Future<Map<Candidate, List<Location>>> findInheritedMemberUses({
  required LspClient client,
  required HierarchyLookup lookup,
  required List<Candidate> members,
  required bool Function(Location member) isChecked,
  required int concurrency,
}) async {
  if (members.isEmpty) {
    return const {};
  }
  _log.info(
    'Looking up the subtypes that inherit ${plural(members.length, 'member', 'members')}…',
  );
  final referencesOf = CachedMap<Location, Future<List<Location>>>(
    (member) => client.references(.parse(member.uri), member.range.start),
  );
  final usesOf = await mapPooled(
    members,
    concurrency,
    (member) => _usesOf(
      member,
      member.containerSymbol!,
      lookup,
      isChecked,
      referencesOf,
    ),
  );
  return {for (final (i, uses) in usesOf.indexed) members[i]: ?uses};
}

/// Returns the uses of the members that a subtype of [type] inherits along
/// with [member], or `null` when [member] has to be kept.
Future<List<Location>?> _usesOf(
  Candidate member,
  DocumentSymbol type,
  HierarchyLookup lookup,
  bool Function(Location member) isChecked,
  CachedMap<Location, Future<List<Location>>> referencesOf,
) async {
  try {
    final inherited = await lookup.inheritedAlongWith(
      .new(uri: member.uri.toString(), range: type.selectionRange),
      .of(member.symbol),
    );
    if (!inherited.every(isChecked)) {
      return null;
    }
    return [for (final other in inherited) ...await referencesOf[other]];
  } on LspRequestException catch (e) {
    recordProblem(
      _lookupFailed,
      e,
      path: member.path,
      position: member.symbol.selectionRange.start,
      name: [?member.container, member.symbol.name].join('.'),
    );
    return null;
  }
}
