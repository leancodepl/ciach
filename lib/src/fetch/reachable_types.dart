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
  ReachableTypes._(this._internal);

  static Future<ReachableTypes> find({
    required ExposedTypes exposedTypes,
    required SourceIndex sources,
    required Set<String> scannedPaths,
    required Set<String> openedPaths,
    required PublicApi api,
    required Map<Candidate, List<Location>> refsByCandidate,
  }) async {
    bool isNamedOutside(Location loc) {
      final path = SourceIndex.pathOf(loc.uri);
      return api.isImportable(path) &&
          !scannedPaths.contains(path) &&
          !sources.isDocReference(loc);
    }

    TopLevelName nameOf(Candidate declaration) =>
        exposedTypes.nameIn(declaration.path, declaration.key.name);
    final types = refsByCandidate.keys.where((candidate) => candidate.isType);
    final reached = await exposedTypes.reachableIn(
      scannedPaths.union(openedPaths.where(api.isImportable).toSet()),
      isVisible: api.exposes,
      roots: {
        for (final MapEntry(key: candidate, value: refs)
            in refsByCandidate.entries)
          if (candidate.container == null && refs.any(isNamedOutside))
            nameOf(candidate),
      },
    );
    if (reached == null) {
      return ._(const {});
    }
    return ._({
      for (final type in types)
        if (!api.exposes(type.path, type.key.name) &&
            !reached.contains(nameOf(type)))
          type.key,
    });
  }

  /// The types that no other package can hold an instance of.
  final Set<DeclKey> _internal;

  /// Whether no other package can hold an instance of [member]'s type.
  bool isInternal(Candidate member) => _internal.contains(member.containerKey);
}
