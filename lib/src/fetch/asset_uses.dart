/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/collect/flutter_gen_asset.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/files.dart';
import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;

/// Finds the uses of FlutterGen assets that name no getter of an asset:
///
/// - through the `values` list or the `path` of a directory;
/// - through the path of the asset in a string of the Dart code or in a YAML
///   file at the root of the package, such as `flutter_launcher_icons.yaml`;
/// - through a string that such a path starts with, such as `'assets/flags/'`
///   in `'assets/flags/$code.png'`;
/// - through the name of the file in another asset, such as a JSON file.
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
    final assets = {
      for (final candidate in candidates) ?candidate.asset: candidate,
    };
    if (assets.isEmpty) {
      return candidates;
    }
    final generatedFiles = {
      for (final candidate in assets.values) candidate.path,
    };
    final usedMembers = await _usedDirectoryMembers(generatedFiles);
    final usedLists = {
      for (final (:type, :member) in usedMembers)
        if (member.element.name == _valuesName) type,
    };
    final paths = [
      for (final (:type, :member) in usedMembers)
        ?flutterGenPathIn(_sources, type.path, member),
      ..._stringsNaming(assets.keys, except: generatedFiles),
    ];
    final namedByOthers = _namedByOthers(assets.keys).toSet();
    bool isUsed(FlutterGenAsset asset) =>
        usedLists.contains(assets[asset]!.containerKey) ||
        paths.any((text) => _names(text, asset.path)) ||
        namedByOthers.contains(asset);
    return candidates.whereNot((c) => c.asset?.let(isUsed) ?? false).toList();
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
    final uses = await mapPooled(
      members,
      _concurrency,
      (it) => _isUsed(it.type.path, it.member),
    );
    return [
      for (final (i, member) in members.indexed)
        if (uses[i]) member,
    ];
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

  /// Returns the strings that can name one of [assets], from the Dart code,
  /// without the files in [except], and from the YAML files: each has the first
  /// directory of an asset, or the name of an asset without a directory.
  Iterable<String> _stringsNaming(
    Iterable<FlutterGenAsset> assets, {
    required Set<String> except,
  }) sync* {
    final firstNames = {
      for (final asset in assets) asset.path.split('/').first,
    };
    bool isRelevant(String text) => firstNames.any(text.contains);
    for (final path in _analyzedFiles.whereNot(except.contains)) {
      if (!isRelevant(_sources.content(path))) {
        continue;
      }
      final tokens = _sources.tokens(path);
      if (!tokens.isBalanced) {
        // The strings are unknown, so keep every asset.
        yield* firstNames;
      }
      yield* tokens.all.map((token) => token.text).nonNulls.where(isRelevant);
    }
    for (final root in {for (final asset in assets) asset.packageRoot}) {
      yield* _yamlStringsIn(root).where(isRelevant);
    }
  }

  /// Returns the strings in the pubspec.yaml in [packageRoot], except those that
  /// register assets, and the whole text of each other YAML file in it.
  static Iterable<String> _yamlStringsIn(String packageRoot) {
    final pubspec = readPubspec(packageRoot).yaml;
    return [
      ..._stringsIn({
        ...?pubspec,
        if (pubspec?['flutter'] case final Map<Object?, Object?> flutter)
          'flutter': {...flutter}
            ..remove('assets')
            ..remove('deferred-components'),
      }),
      for (final file in Directory(packageRoot).listSync().whereType<File>())
        if (const {'.yaml', '.yml'}.contains(p.extension(file.path)) &&
            p.basename(file.path) != 'pubspec.yaml')
          ?readSource(file.path),
    ];
  }

  static Iterable<String> _stringsIn(Object? yaml) => switch (yaml) {
    final String text => [text],
    final List<Object?> items => items.expand(_stringsIn),
    final Map<Object?, Object?> map => map.values.expand(_stringsIn),
    _ => const [],
  };

  /// Returns those of [assets] whose file name is in the text of another one. A
  /// binary file has no text.
  static Iterable<FlutterGenAsset> _namedByOthers(
    Iterable<FlutterGenAsset> assets,
  ) sync* {
    final byName = assets.groupListsBy((it) => p.posix.basename(it.path));
    final lengths = byName.keys.groupFoldBy<String, Set<int>>(
      p.posix.extension,
      (lengths, name) => {...?lengths, name.length},
    );
    for (final asset in assets) {
      if (readSource(asset.absolutePath) case final text?) {
        yield* _possibleNamesIn(text, lengths)
            .where(byName.containsKey)
            .toSet()
            .expand((name) => byName[name]!)
            .where((named) => named != asset);
      }
    }
  }

  /// Returns the parts of [text] that end in an extension in [lengths] and have
  /// one of the lengths that it maps to. Looking these up takes one pass over
  /// [text], and a search for each file name would take one pass per name.
  static Iterable<String> _possibleNamesIn(
    String text,
    Map<String, Set<int>> lengths,
  ) sync* {
    for (final MapEntry(key: extension, value: nameLengths)
        in lengths.entries) {
      for (final match in extension.allMatches(text)) {
        for (final length in nameLengths) {
          if (match.end >= length) {
            yield text.substring(match.end - length, match.end);
          }
        }
      }
    }
  }

  /// Whether [text] has [path] in it, or is a start of [path] that ends in or
  /// after its first directory.
  static bool _names(String text, String path) {
    if (text.contains(path)) {
      return true;
    }
    final key = withoutPackagePrefix(text);
    final start = key.startsWith('/') ? key.substring(1) : key;
    return path.startsWith(start) &&
        (start.contains('/') || path.startsWith('$start/'));
  }
}
