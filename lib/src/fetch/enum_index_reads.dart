/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/hierarchy_lookup.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, TypeHierarchyItem;

const _failed =
    'Could not find where the code reads the `index` of this enum; its unused values are not removed.';

/// Finds the enums whose `index` the analyzed files read.
///
/// The server finds the uses of `Enum.index`, which all enums share. The static
/// type of the expression before `.index` says which enum a use reads. When
/// that type isn't one enum, as with `Enum` or a type parameter, or when the
/// server can't tell it, the use counts for every enum.
final class EnumIndexReads {
  EnumIndexReads({
    required LspClient client,
    required SourceIndex sources,
    required Iterable<String> analyzedFiles,
    required DynamicUses dynamicUses,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _analyzedFiles = analyzedFiles.toSet(),
       _dynamicUses = dynamicUses,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final Set<String> _analyzedFiles;
  final DynamicUses _dynamicUses;
  final int _concurrency;

  late final _isRead = CachedMap<DeclarationPosition, Future<bool>>(_find);

  /// The enums that the uses of a member named `index` read, by the location of
  /// the member. `null` stands for every enum.
  late final _enumsReadBy =
      CachedMap<Location, Future<Set<DeclarationPosition?>>>(_findEnums);

  /// Whether the code reads the `index` of the enum named at [name].
  Future<bool> of(DeclarationPosition name) => _isRead[name];

  Future<bool> _find(DeclarationPosition name) async {
    if (await _dynamicUses.hasUseOf('index')) {
      return true;
    }
    try {
      final item = (await _client.typeHierarchyItems(
        File(name.path).uri,
        name.name,
      )).firstOrNull;
      if (item == null) {
        return true;
      }
      for (final supertype in await _client.allSupertypes(item)) {
        for (final member in await _indexMembersOf(supertype)) {
          final enums = await _enumsReadBy[member];
          // A use of `index` in another interface can read any enum that
          // implements it.
          if (_isCoreEnum(supertype)
              ? enums.contains(null) || enums.contains(name)
              : enums.isNotEmpty) {
            return true;
          }
        }
      }
      return false;
    } on LspRequestException catch (e) {
      recordProblem(_failed, e, path: name.path, position: name.name);
      return true;
    }
  }

  Future<Iterable<Location>> _indexMembersOf(TypeHierarchyItem type) async =>
      membersOf(
        .new(uri: type.uri, range: type.selectionRange),
        await _client.documentSymbol(.parse(type.uri)),
        (member) => member.name == 'index',
      );

  static bool _isCoreEnum(TypeHierarchyItem type) =>
      type.name == 'Enum' && type.uri.endsWith('/lib/core/enum.dart');

  Future<Set<DeclarationPosition?>> _findEnums(Location member) async {
    final uses = await _client.references(
      .parse(member.uri),
      member.range.start,
    );
    final enums = await mapPooled(
      uses
          .where((use) => _analyzedFiles.contains(SourceIndex.pathOf(use.uri)))
          .toList(),
      _concurrency,
      _enumReadBy,
    );
    return enums.toSet();
  }

  /// The enum whose `index` is read at [use], or `null` when that can be any
  /// enum.
  Future<DeclarationPosition?> _enumReadBy(Location use) async {
    final path = SourceIndex.pathOf(use.uri);
    final offset = _sources.offsetOf(path, use.range.start);
    if (offset == null) {
      return null;
    }
    final code = _sources.codeWithoutComments(path);
    final access = _memberAccess.firstMatch(code.substring(0, offset));
    if (access == null) {
      return await _enumAround(use);
    }
    final type = (await _client.typeDefinition(
      .parse(use.uri),
      _sources.positionOf(path, access.start),
    )).singleOrNull;
    if (type == null) {
      return null;
    }
    final typePath = SourceIndex.pathOf(type.uri);
    final nameStart = _sources.offsetOf(typePath, type.range.start);
    return nameStart != null &&
            _enumKeyword.hasMatch(
              _sources.codeWithoutComments(typePath).substring(0, nameStart),
            )
        ? (path: typePath, name: type.range.start)
        : null;
  }

  /// The enum whose body has the bare `index` at [use], or `null` when there is
  /// none. The `index` of a pattern such as `Status(:final index)` is a
  /// variable, and `:` follows the one in `Status(index: 1)`.
  Future<DeclarationPosition?> _enumAround(Location use) async {
    final path = SourceIndex.pathOf(use.uri);
    final tokens = await _sources.semanticTokensOf(_client, path);
    final end = _sources.offsetOf(path, use.range.end)!;
    if (tokens.startingAt(use.range.start)?.type != 'property' ||
        _colon.matchAsPrefix(_sources.codeWithoutComments(path), end) != null) {
      return null;
    }
    final symbols = await _client.documentSymbol(.parse(use.uri));
    final enumAround = symbols
        .firstWhereOrNull(
          (symbol) =>
              symbol.kind == .enum$ && symbol.range.contains(use.range.start),
        )
        ?.let((symbol) => (path: path, name: symbol.selectionRange.start));
    return enumAround;
  }
}

/// The `.`, `?.` or `..` before a member name, with the whitespace around it.
final _memberAccess = RegExp(r'\s*\??\.{1,2}\s*$');

final _enumKeyword = RegExp(r'\benum\s+$');

final _colon = RegExp(r'\s*:');
