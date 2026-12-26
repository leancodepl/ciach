/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Whether a class's superclass needs constructor arguments.
typedef SuperclassNeedsArguments = Future<bool> Function(Candidate cls);

/// The remove-safety pre-pass: facts gathered up front so the reporting loop
/// stays a set of cheap lookups when deciding which findings are report-only
/// (`removalBlocked`) because auto-removing them would break the build.
///
/// * [deadClasses] — classes that nothing uses. Each is removed as one node,
///   with its constructors, which must not be reported or removed on their own.
/// * [emptiedEnums] — enums every one of whose values would be removed while
///   the enum type itself stays, leaving `enum E {}` (a compile error).
/// * [blockedCtorClasses] — live classes all of whose constructors are dead:
///   removing them synthesizes an implicit default constructor that strands
///   `final` fields or calls a super constructor that needs arguments.
/// * [enumValuesIterated] — enums whose values are all reachable through
///   `.values` iteration, so a value reached only that way is used, not dead,
///   and is suppressed entirely rather than reported.
/// * [deadExtensions] — extensions nothing names and every member of which is
///   dead: reported and removed whole, like a dead class.
/// * [usedExtensions] — extensions with a member that code uses.
class RemoveSafety {
  const RemoveSafety({
    required this.deadClasses,
    required this.emptiedEnums,
    required this.blockedCtorClasses,
    required this.enumValuesIterated,
    required this.deadExtensions,
    required this.usedExtensions,
  });

  static Future<RemoveSafety> analyze(
    SourceIndex sources,
    Map<Candidate, RefStatus> statuses,
    Map<Candidate, List<Location>> refsByCandidate,
    SuperclassNeedsArguments superclassNeedsArguments,
  ) async {
    final candidates = statuses.keys;
    bool isUnused(Candidate candidate) => statuses[candidate] == .unused;
    // The declarations with a part, such as an enum value, that [isPart]
    // accepts, when all of these parts are unused.
    Set<DeclKey> allPartsUnused(bool Function(Candidate) isPart) => {
      for (final MapEntry(:key, value: parts)
          in candidates
              .where(isPart)
              .groupListsBy((c) => c.containerKey)
              .entries)
        if (parts.every(isUnused)) ?key,
    };

    final enums = candidates
        .where((c) => c.symbol.kind == .enum$ && !c.isEnumValue)
        .toList();
    final enumValuesIterated = {
      for (final type in enums)
        if (refsByCandidate[type]!.any(sources.isDotValuesRef) ||
            sources.enumIteratesOwnValues(type))
          type.key,
    };
    // An enum that isn't a candidate can't be proved to be removed, so it
    // counts as one that stays.
    final emptiedEnums = allPartsUnused((c) => c.isEnumValue)
        .difference(enumValuesIterated)
        .difference({for (final type in enums.where(isUnused)) type.key});

    final classes = candidates.where((c) => c.symbol.kind == .class$);
    final deadClasses = {for (final type in classes.where(isUnused)) type.key};
    final classByKey = {for (final type in classes) type.key: type};
    final blockedCtorClasses = <DeclKey>{};
    // A dead class is removed whole (its constructors go with it), so its
    // constructors are never reported on their own — nothing to guard.
    for (final key in allPartsUnused(
      (c) => c.symbol.kind == .constructor,
    ).difference(deadClasses)) {
      // No declaration to inspect: block.
      final type = classByKey[key];
      if (type == null ||
          sources.classHasFinalInstanceField(type) ||
          await superclassNeedsArguments(type)) {
        blockedCtorClasses.add(key);
      }
    }

    final extensionMembers = candidates
        .where((c) => c.isExtensionMember && !c.isLocalFunctionOfMember)
        .groupListsBy((c) => c.containerKey);
    final deadExtensions = {
      // Unnamed extensions on one type share a key; merging can only keep.
      for (final MapEntry(:key, value: extensions)
          in candidates
              .where((c) => c.isExtension)
              .groupListsBy((c) => c.key)
              .entries)
        // Every member counts, so one excluded by `--kinds`/`--no-public`
        // keeps the extension.
        if (extensions.every(isUnused) &&
            (extensionMembers[key]?.where(isUnused).length ?? 0) ==
                extensions.map((e) => e.symbol.children?.length ?? 0).sum)
          key,
    };
    final usedExtensions = {
      for (final MapEntry(:key, value: members) in extensionMembers.entries)
        if (members.any((member) => statuses[member] == .used)) ?key,
    };

    return .new(
      deadClasses: deadClasses,
      emptiedEnums: emptiedEnums,
      blockedCtorClasses: blockedCtorClasses,
      enumValuesIterated: enumValuesIterated,
      deadExtensions: deadExtensions,
      usedExtensions: usedExtensions,
    );
  }

  final Set<DeclKey> deadClasses;
  final Set<DeclKey> emptiedEnums;
  final Set<DeclKey> blockedCtorClasses;
  final Set<DeclKey> enumValuesIterated;
  final Set<DeclKey> deadExtensions;
  final Set<DeclKey> usedExtensions;

  /// Whether [candidate] is one of the [usedExtensions]. A declaration of
  /// another kind in the same file can share its key.
  bool isUsedExtension(Candidate candidate) =>
      candidate.isExtension && usedExtensions.contains(candidate.key);
}
