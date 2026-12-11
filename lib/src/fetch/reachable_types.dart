import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/collect/top_level_name.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The types that no other package can hold an instance of, when
/// `exported-packages` lists a package.
///
/// A type is reachable when another package can import it, or when
/// [ExposedTypes] finds that a declaration another package can import
/// exposes it. A mention in an importable file whose declarations the scan
/// doesn't collect, such as a generated file or one outside the scanned
/// package, makes a type reachable too, and with it the types that it
/// exposes.
final class ReachableTypes {
  ReachableTypes._(this._filesOf);

  static Future<ReachableTypes> find({
    required ExposedTypes exposedTypes,
    required SourceIndex sources,
    required Set<String> scannedPaths,
    required PublicApi api,
    required List<Candidate> candidates,
    required List<List<Location>> refs,
  }) async {
    bool isNamedOutside(Location loc) {
      final path = SourceIndex.pathOf(loc.uri);
      return api.isImportable(path) &&
          !scannedPaths.contains(path) &&
          !sources.isDocReference(loc);
    }

    TopLevelName nameOf(Candidate type) =>
        exposedTypes.nameIn(type.path, type.key.name);
    final types = [
      for (final (i, candidate) in candidates.indexed)
        if (candidate.isType) (type: candidate, refs: refs[i]),
    ];
    final reached = await exposedTypes.reachableIn(
      scannedPaths,
      isVisible: api.exposes,
      roots: {
        for (final (:type, :refs) in types)
          if (refs.any(isNamedOutside)) nameOf(type),
      },
    );
    if (reached == null) {
      return ._(const {});
    }
    return ._({
      for (final (:type, :refs) in types)
        if (!api.exposes(type.path, type.key.name) &&
            !reached.contains(nameOf(type)))
          type.key: {
            type.path,
            for (final loc in refs) SourceIndex.pathOf(loc.uri),
          },
    });
  }

  /// For each internal type, the files naming it, where its members are most
  /// likely used.
  final Map<DeclKey, Set<String>> _filesOf;

  /// Whether no other package can hold an instance of [member]'s type.
  bool isInternal(Candidate member) =>
      _filesOf.containsKey(member.containerKey);

  /// The files where [member] of an internal type is most likely used.
  Set<String> filesFor(Candidate member) => _filesOf[member.containerKey]!;

  /// Whether [member] is reachable only if its type is. Members of
  /// extensions are reached only by importing them, and private members,
  /// such as the members of a private type that no public declaration
  /// exposes, not at all.
  static bool isGated(Candidate member) =>
      member.container != null &&
      member.containerOutline?.element.kind != .extension &&
      !member.isPrivate;
}
