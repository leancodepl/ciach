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
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, TypeHierarchyItem;

const _failed =
    'Could not find where the code reads the `index` of this enum; its unused values before a used one are not removed.';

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
          if (enums.contains(null) || enums.contains(name)) {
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
    return {...enums, if (await _isReadInPattern(member)) null};
  }

  /// Whether a pattern such as `Status(index: 1)` reads [member]. The reference
  /// search of the server in Dart 3.13 misses such a use.
  Future<bool> _isReadInPattern(Location member) async {
    final fields = await mapPooled(
      _analyzedFiles
          .where((path) => _patternField.hasMatch(_sources.content(path)))
          .toList(),
      _concurrency,
      (path) async => [
        for (final token in await _sources.semanticTokensOf(_client, path))
          if (token.type == 'property' && token.text == 'index')
            if (_sources.offsetOf(path, token.start) case final start?
                when _patternField.matchAsPrefix(
                      _sources.codeWithoutComments(path),
                      start,
                    ) !=
                    null)
              (uri: File(path).uri, position: token.start),
      ],
    );
    final definitions = await mapPooled(
      fields.flattened.toList(),
      _concurrency,
      (field) => _client.definition(field.uri, field.position),
    );
    return definitions.flattened.any(
      (definition) =>
          definition.uri == member.uri &&
          definition.range.start == member.range.start,
    );
  }

  /// The enum whose `index` is read at [use], or `null` when that can be any
  /// enum.
  Future<DeclarationPosition?> _enumReadBy(Location use) async {
    final path = SourceIndex.pathOf(use.uri);
    final offset = _sources.offsetOf(path, use.range.start);
    if (offset == null) {
      return null;
    }
    final start = _accessStart(_sources.codeWithoutComments(path), offset);
    if (start == null) {
      return await _enumAround(use);
    }
    final type = (await _client.typeDefinition(
      .parse(use.uri),
      _sources.positionOf(path, start),
    )).singleOrNull;
    if (type == null) {
      return null;
    }
    final symbols = await _client.documentSymbol(.parse(type.uri));
    return symbolNamedAt(symbols, type.range.start)?.kind == .enum$
        ? (path: SourceIndex.pathOf(type.uri), name: type.range.start)
        : null;
  }

  /// The enum whose body has the bare `index` at [use], or `null` when there is
  /// none, or when `:` follows, as in the patterns `Status(index: 1)` and
  /// `Status(:final index)`. The server gives the second one an empty range
  /// before the `:`.
  Future<DeclarationPosition?> _enumAround(Location use) async {
    final path = SourceIndex.pathOf(use.uri);
    final end = _sources.offsetOf(path, use.range.end)!;
    if (_sources.codeWithoutComments(path).startsWith(_colon, end)) {
      return null;
    }
    final symbols = await _client.documentSymbol(.parse(use.uri));
    final symbol = symbolCovering(symbols, use.range.start);
    return symbol?.kind == .enum$
        ? (path: path, name: symbol!.selectionRange.start)
        : null;
  }
}

/// Returns the offset of the `.`, `?.` or `..` before the member name at
/// [offset] in [code], with the whitespace before it, or `null` when there is
/// none.
int? _accessStart(String code, int offset) =>
    switch (_memberAccess.matchAsPrefix(code, offset)) {
      final RegExpMatch match => offset - match.namedGroup('access')!.length,
      _ => null,
    };

/// Matches backwards from a member name, so that a match doesn't search the
/// file from its start. The semantic tokens don't cover the `.`.
final _memberAccess = RegExp(r'(?<=(?<access>\s*\??\.{1,2}\s*))');

/// Finds the files and tokens that may be the field of a pattern. The type of
/// the token rules out a named argument.
final _patternField = RegExp(r'\bindex\s*:');

final _colon = RegExp(r'\s*:');
