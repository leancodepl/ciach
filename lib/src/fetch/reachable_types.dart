import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/workspace/public_api.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The types in the packages of `exported-packages` that no other package can
/// hold an instance of.
///
/// A type is reachable when another package can import it, or when
/// [ExposedTypes] finds that a declaration another package can import
/// exposes it. A mention in an importable file whose declarations the scan
/// doesn't collect, such as a generated file or one outside the scanned
/// package, makes it reachable too.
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
    final scanned = scannedPaths.where(api.isImportable).toSet();
    final reached = await exposedTypes.reachableIn(
      scanned,
      isVisible: api.exposes,
    );
    if (reached == null) {
      return ._(const {});
    }
    bool isReachable(Candidate type, List<Location> refs) =>
        api.isImportable(type.path) &&
        (api.exposes(type.path, type.key.name) ||
            reached.contains(exposedTypes.nameIn(type.path, type.key.name)) ||
            refs.any(
              (loc) =>
                  api.isImportable(SourceIndex.pathOf(loc.uri)) &&
                  !scanned.contains(SourceIndex.pathOf(loc.uri)) &&
                  !sources.isDocReference(loc),
            ));
    return ._({
      for (final (i, candidate) in candidates.indexed)
        if (candidate.isType && !isReachable(candidate, refs[i]))
          candidate.key: {
            candidate.path,
            for (final loc in refs[i]) SourceIndex.pathOf(loc.uri),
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
