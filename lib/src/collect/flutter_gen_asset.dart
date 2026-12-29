/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

/// An asset for which FlutterGen generated a getter or a constant.
final class FlutterGenAsset {
  const FlutterGenAsset({required this.packageRoot, required this.path});

  /// Returns the asset that [outline], a declaration in the FlutterGen file at
  /// [dartFile], stands for, such as `assets/logo.png` for
  /// `AssetGenImage get logo => const AssetGenImage('assets/logo.png');`.
  ///
  /// Returns `null` for the code that FlutterGen writes around the assets, and
  /// for a file that the package doesn't have. Returns `null` also for a
  /// variant for a pixel ratio, such as `assets/2.0x/logo.png`, because Flutter
  /// can load it when code uses `assets/logo.png`.
  static FlutterGenAsset? of(
    SourceIndex sources,
    PackageResolver packages,
    String dartFile,
    Outline outline,
  ) {
    if (!const <OutlineKind>{.getter, .field}.contains(outline.element.kind)) {
      return null;
    }
    final packageRoot = packages.packageRootOf(p.dirname(dartFile));
    final path = flutterGenPathIn(sources, dartFile, outline);
    if (packageRoot == null || path == null) {
      return null;
    }
    final asset = FlutterGenAsset(packageRoot: packageRoot, path: path);
    return !asset._isPixelRatioVariant && File(asset.absolutePath).existsSync()
        ? asset
        : null;
  }

  /// The root of the package that has the asset, absolute.
  final String packageRoot;

  /// The POSIX path of the asset, relative to [packageRoot].
  final String path;

  String get absolutePath => absoluteUnder(path, packageRoot);

  /// Whether the asset is in a directory such as `2.0x`.
  bool get _isPixelRatioVariant {
    final directory = p.posix.basename(p.posix.dirname(path));
    return directory.endsWith('x') &&
        double.tryParse(directory.substring(0, directory.length - 1)) != null;
  }
}

/// Returns the path of the asset or the directory that [outline], a declaration
/// in the FlutterGen file at [dartFile], names in its first string literal, or
/// `null` when it has none.
String? flutterGenPathIn(
  SourceIndex sources,
  String dartFile,
  Outline outline,
) => sources
    .offsetsOf(dartFile, outline.codeRange)
    ?.let((range) => sources.tokens(dartFile).between(range.start, range.end))
    .firstWhereOrNull((token) => token.kind == .string)
    ?.stringValue
    ?.let(_withoutPackagePrefix);

/// Returns the asset path in [key], which can start with `packages/<name>/` for
/// an asset of another package.
String _withoutPackagePrefix(String key) => switch (key.split('/')) {
  ['packages', _, ...final rest] when rest.isNotEmpty => rest.join('/'),
  _ => key,
};
