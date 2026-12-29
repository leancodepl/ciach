/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:math';

import 'package:ciach/src/collect/flutter_gen_asset.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

/// Finds which of some assets a text can name.
final class AssetSearch {
  AssetSearch(Iterable<FlutterGenAsset> assets)
    : _byFileName = assets.groupListsBy((it) => p.posix.basename(it.path)),
      _longestPath = assets.map((it) => it.path.length).max {
    for (final asset in assets) {
      for (final directories in _directoriesIn(asset.path)) {
        (_byDirectories[directories] ??= []).add(asset);
      }
    }
  }

  final Map<String, List<FlutterGenAsset>> _byFileName;

  /// The assets by each run of directories in their paths: an asset
  /// `assets/flags/de.png` is under `assets`, `assets/flags` and `flags`.
  final _byDirectories = <String, List<FlutterGenAsset>>{};

  final int _longestPath;

  /// The lengths of the file names with each extension.
  late final _lengths = _byFileName.keys
      .whereNot(_plainFileNames.contains)
      .groupFoldBy<String, Set<int>>(
        p.posix.extension,
        (lengths, name) => (lengths ?? {})..add(name.length),
      );

  /// The file names without an extension, such as `LICENSE`.
  late final _plainFileNames = _byFileName.keys
      .where((name) => p.posix.extension(name).isEmpty)
      .toSet();

  /// Returns whether [source] has a part of the path of an asset, so that
  /// a string in it can name one.
  bool canNameAsset(String source) => _byDirectories.keys
      .whereNot((directories) => directories.contains('/'))
      .followedBy(_lengths.keys)
      .followedBy(_plainFileNames)
      .any(source.contains);

  /// Returns the assets whose file name is in [text].
  Iterable<FlutterGenAsset> namedIn(String text) => {
    ..._partsWithExtension(text).where(_byFileName.containsKey),
    ..._plainFileNames.where(text.contains),
  }.expand((name) => _byFileName[name]!);

  /// Returns the parts of [text] that are as long as a file name with the
  /// extension that they end in. Looking these up takes one pass over [text],
  /// and a search for each file name would take one pass per name.
  Iterable<String> _partsWithExtension(String text) sync* {
    for (final MapEntry(key: extension, value: lengths) in _lengths.entries) {
      for (final match in extension.allMatches(text)) {
        for (final length in lengths.where((it) => it <= match.end)) {
          yield text.substring(match.end - length, match.end);
        }
      }
    }
  }

  /// Returns the assets whose path can continue [text], as the path
  /// `assets/flags/de.png` continues these texts:
  ///
  /// - `asset:///assets/fl`, which ends in a start of the path;
  /// - `asset:///assets`, which ends in the first directory;
  /// - `flags/`, which starts at a later directory, for code that adds the
  ///   directories before it.
  Iterable<FlutterGenAsset> continuing(String text) sync* {
    for (var i = max(0, text.length - _longestPath); i < text.length; i++) {
      final end = text.substring(i);
      final lastSlash = end.lastIndexOf('/');
      if (lastSlash >= 0) {
        yield* _in(end.substring(0, lastSlash)).where(
          (it) =>
              it.path.startsWith(end) ||
              i == 0 && '/${it.path}'.contains('/$end'),
        );
      } else if (i == 0 || text[i - 1] == '/') {
        yield* _in(end).where((it) => it.path.startsWith('$end/'));
      }
    }
  }

  List<FlutterGenAsset> _in(String directories) =>
      _byDirectories[directories] ?? const [];

  /// Returns each run of directories in [path].
  static Set<String> _directoriesIn(String path) {
    final names = path.split('/')..removeLast();
    return {
      for (final start in Iterable<int>.generate(names.length))
        for (final end in Iterable<int>.generate(names.length - start))
          names.sublist(start, start + end + 1).join('/'),
    };
  }
}
