import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/exposed_types.dart';
import 'package:ciach/src/collect/top_level_name.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:ciach/src/workspace/public_api.dart';

/// The types that no other package can hold an instance of, when
/// `exported-packages` lists a package.
///
/// A type is reachable when another package can import it, or when
/// [ExposedTypes] finds that a declaration another package can import
/// exposes it. An importable file whose declarations aren't read, such as a
/// generated file or one outside the scanned package, makes every declaration
/// that it names reachable, and with it the types that they expose.
final class ReachableTypes {
  ReachableTypes._(this._internal);

  /// Checks which of [types] are reachable. [readPaths] are the files whose
  /// declarations are read, and the other files under [analysisRoot] are
  /// searched for names. When a file can't be read, every type is reachable.
  static Future<ReachableTypes> find(
    Iterable<Candidate> types, {
    required ExposedTypes exposedTypes,
    required SourceIndex sources,
    required Set<String> readPaths,
    required String analysisRoot,
    required PublicApi api,
  }) async {
    final Set<TopLevelName> namedOutside;
    try {
      namedOutside = {
        for (final path in allDartFilesUnder(analysisRoot))
          if (api.isImportable(path) && !readPaths.contains(path))
            for (final token in sources.tokens(path).all)
              if (token.isWord) exposedTypes.nameIn(path, token.lexeme),
      };
    } on FileSystemException {
      return ._(const {});
    }
    final reached = await exposedTypes.reachableIn(
      readPaths,
      isVisible: api.exposes,
      roots: namedOutside,
    );
    if (reached == null) {
      return ._(const {});
    }
    return ._({
      for (final type in types)
        if (!api.exposes(type.path, type.key.name) &&
            !reached.contains(exposedTypes.nameIn(type.path, type.key.name)))
          type.key,
    });
  }

  /// The types that no other package can hold an instance of.
  final Set<DeclKey> _internal;

  /// Whether no other package can hold an instance of [member]'s type.
  bool isInternal(Candidate member) => _internal.contains(member.containerKey);
}
