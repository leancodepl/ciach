/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/flutter_gen_asset.dart';
import 'package:ciach/src/fetch/asset_search.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

/// Finds the uses of FlutterGen assets that name no getter of an asset:
///
/// - through the `values` list or the `path` of a directory;
/// - through the name of the file in a string of the Dart code, in a YAML file
///   at the root of the package, such as `flutter_launcher_icons.yaml`, or in
///   another asset, such as a JSON file;
/// - through a string that the path of the asset can continue, such as
///   `'assets/flags/'` in `'assets/flags/$code.png'`.
final class AssetUses {
  AssetUses({
    required LspClient client,
    required SourceIndex sources,
    required Iterable<String> analyzedFiles,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _analyzedFiles = analyzedFiles,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final Iterable<String> _analyzedFiles;
  final int _concurrency;

  /// Returns [candidates] without the assets that have such a use.
  Future<List<Candidate>> withoutUsedAssets(List<Candidate> candidates) async {
    final assets = [for (final candidate in candidates) ?candidate.asset];
    if (assets.isEmpty) {
      return candidates;
    }
    final generatedFiles = {
      for (final candidate in candidates)
        if (candidate.asset != null) candidate.path,
    };
    final packageRoots = {for (final asset in assets) asset.packageRoot};
    final usedMembers = await _usedDirectoryMembers(generatedFiles);
    final usedLists = {
      for (final (:type, :member) in usedMembers)
        if (member.element.name == _valuesName) type,
    };
    final search = AssetSearch(assets);
    final texts = {
      for (final (:type, :member) in usedMembers)
        ?flutterGenPathIn(_sources, type.path, member),
      ..._dartStrings(search, assets, except: generatedFiles),
      for (final root in packageRoots) ..._yamlTextsIn(root),
    };
    final used = {
      for (final text in texts) ...[
        ...search.namedIn(text),
        ...search.continuing(text),
      ],
      for (final file in {
        for (final asset in assets) asset.absolutePath,
        ...packageRoots.expand(_registeredAssets),
      })
        ...search
            .namedIn(readText(file) ?? '')
            .where((asset) => asset.absolutePath != file),
    };
    return candidates
        .whereNot(
          (c) =>
              used.contains(c.asset) ||
              c.asset != null && usedLists.contains(c.containerKey),
        )
        .toList();
  }

  /// Returns the `values` lists and the `path` getters that code uses, among
  /// those that FlutterGen wrote for directories in [generatedFiles], with
  /// their classes.
  Future<List<({DeclKey type, Outline member})>> _usedDirectoryMembers(
    Set<String> generatedFiles,
  ) async {
    final members = [
      for (final file in generatedFiles)
        for (final type in _client.cachedOutline(.file(file))!.children)
          for (final member in type.children)
            if (const {_valuesName, 'path'}.contains(member.element.name))
              (type: DeclKey(file, type.element.name), member: member),
    ];
    final used = await mapPooled(
      members,
      _concurrency,
      (it) async => await _isUsed(it.type.path, it.member) ? it : null,
    );
    return used.nonNulls.toList();
  }

  static const _valuesName = 'values';

  /// Returns whether code uses [member], a declaration in the file at [path]. A
  /// member whose uses the server fails to find counts as used.
  Future<bool> _isUsed(String path, Outline member) async {
    try {
      final uses = await _client.references(.file(path), member.nameStart);
      return uses.isNotEmpty;
    } on LspRequestException {
      return true;
    }
  }

  /// Returns the strings of the Dart files that can name an asset, without the
  /// files in [except]. A file whose strings are unknown can use every one of
  /// [assets], so their paths stand for its strings.
  Iterable<String> _dartStrings(
    AssetSearch search,
    List<FlutterGenAsset> assets, {
    required Set<String> except,
  }) => _analyzedFiles
      .whereNot(except.contains)
      .where((path) => search.canNameAsset(_sources.content(path)))
      .map(_sources.tokens)
      .expand(
        (tokens) => tokens.isBalanced
            ? tokens.all.map((token) => token.text).nonNulls
            : assets.map((asset) => asset.path),
      );

  /// Returns the strings in the YAML files in [packageRoot], except those that
  /// register assets in pubspec.yaml, and the whole text of each other file,
  /// which may not parse.
  static Iterable<String> _yamlTextsIn(String packageRoot) sync* {
    final pubspec = readPubspec(packageRoot).yaml;
    yield* _stringsIn({
      ...?pubspec,
      if (pubspec?['flutter'] case final Map<Object?, Object?> flutter)
        'flutter': {...flutter}
          ..removeWhere((key, _) => _assetKeys.contains(key)),
    });
    for (final file in Directory(packageRoot).listSync().whereType<File>()) {
      if (const {'.yaml', '.yml'}.contains(p.extension(file.path)) &&
          p.basename(file.path) != 'pubspec.yaml') {
        yield* _stringsIn(readYamlMap(file.path));
        yield readText(file.path) ?? '';
      }
    }
  }

  /// Returns the absolute paths of the files that pubspec.yaml in [packageRoot]
  /// registers as assets. FlutterGen can leave some of them out.
  static Iterable<String> _registeredAssets(String packageRoot) sync* {
    if (readPubspec(packageRoot).yaml?['flutter']
        case final Map<Object?, Object?> flutter) {
      for (final entry in _assetKeys.expand(
        (key) => _stringsIn(flutter[key]),
      )) {
        final path = absoluteUnder(entry, packageRoot);
        final directory = Directory(path);
        if (directory.existsSync()) {
          yield* directory.listSync().whereType<File>().map((it) => it.path);
        } else {
          yield path;
        }
      }
    }
  }

  /// The keys under `flutter` in pubspec.yaml that register assets.
  static const _assetKeys = {'assets', 'deferred-components'};

  static Iterable<String> _stringsIn(Object? yaml) => switch (yaml) {
    final String text => [text],
    final List<Object?> items => items.expand(_stringsIn),
    final Map<Object?, Object?> map => map.values.expand(_stringsIn),
    _ => const [],
  };
}
