/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Finds what redirecting factories, such as `factory Shape() = Circle;`, use.
///
/// The reference search of the analysis server skips a file that names `Circle`
/// only there, so `Circle` and its constructor would look unused. A server
/// since Dart 3.14.0-75.0.dev finds them. But when `Circle` is a mixin
/// application class, that server still misses the constructor of its
/// superclass that the factory uses.
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, Range;

/// The position of a declaration's name.
typedef DeclarationPosition = ({String path, Position name});

/// A name in the target of a redirecting factory, and the texts of all the
/// names in that target.
typedef _TargetName = ({
  String path,
  String text,
  Range range,
  Set<String> targetNames,
});

/// The target of a redirecting factory: what follows `=` after the parameter
/// list, in code without comments. In a file with a `factory`, this also
/// matches the right side of an assignment such as `(a, b) = c;`, whose names
/// are uses too.
final _target = RegExp(r'(?<=\)\s*=)(?![=>])[^;]*');

final _identifier = RegExp(r'[\w$]+');

/// The declaration of a mixin application class from its name on, such as
/// `Mix = Base with M;` after `class `, up to the name of its superclass. Also
/// matches a type alias, which the superclass can be.
final _mixinApplication = RegExp(
  r'(?<=\b(?:class|typedef)\s+)[\w$]+\s*(?:<[^;]*>)?\s*=\s*(?:[\w$]+\s*\.\s*)?(?=[\w$])',
);

const _unresolvedTarget =
    'Could not resolve the target of a redirecting factory; the declarations it may name are kept.';

/// Finds the uses in the redirecting factories of some files.
final class RedirectingFactories {
  RedirectingFactories({
    required LspClient client,
    required SourceIndex sources,
    required List<Candidate> candidates,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _candidates = candidates,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final List<Candidate> _candidates;
  final int _concurrency;

  /// The content of each file, with its comments blanked.
  late final _code = CachedMap<String, String>(
    (path) => stripComments(_sources.content(path)),
  );

  /// Returns the places in the files at [paths] where redirecting factories
  /// name each class, constructor and type alias, by the position of its
  /// declaration.
  ///
  /// When a request to resolve a name fails, the name counts as a use of each
  /// candidate that it may name.
  Future<Map<DeclarationPosition, List<Location>>> usesIn(
    Iterable<String> paths,
  ) async {
    final names = [
      for (final path in paths)
        if (_sources.content(path).contains('factory')) ..._targetNames(path),
    ];
    final declarations = await mapPooled(names, _concurrency, (name) async {
      try {
        return await _declarationsOf(name);
      } on LspRequestException catch (e) {
        recordProblem(
          _unresolvedTarget,
          e,
          path: name.path,
          position: name.range.start,
          name: name.text,
        );
        return _possibleDeclarationsOf(name);
      }
    });
    final uses = <DeclarationPosition, List<Location>>{};
    for (final (i, name) in names.indexed) {
      final use = Location(
        uri: File(name.path).uri.toString(),
        range: name.range,
      );
      for (final declaration in declarations[i]) {
        uses.putIfAbsent(declaration, () => []).add(use);
      }
    }
    return uses;
  }

  /// The names in the targets of the redirecting factories in the file at
  /// [path].
  Iterable<_TargetName> _targetNames(String path) sync* {
    for (final target in _target.allMatches(_code[path])) {
      final names = _identifier.allMatches(target[0]!).toList();
      final targetNames = {for (final name in names) name[0]!};
      for (final name in names) {
        yield (
          path: path,
          text: name[0]!,
          range: .new(
            start: _sources.positionOf(path, target.start + name.start),
            end: _sources.positionOf(path, target.start + name.end),
          ),
          targetNames: targetNames,
        );
      }
    }
  }

  /// The declarations that [name] uses.
  Future<Set<DeclarationPosition>> _declarationsOf(_TargetName name) async {
    final definitions = await _client.definition(
      File(name.path).uri,
      name.range.start,
    );
    return {
      for (final definition in definitions) ...[
        ..._declarationsAt(definition),
        if (await _superclassOf(definition) case final superclass?)
          ..._constructorsOf(superclass, name.targetNames),
      ],
      // The server looks through a type alias, so it never answers with one.
      for (final candidate in _candidates)
        if (candidate.isTypeAlias && candidate.symbol.name == name.text)
          _positionOf(candidate),
    };
  }

  /// The declarations that [name] may use when the server can't tell: the
  /// types with that name, and every constructor, because [name] may be a type
  /// alias.
  Set<DeclarationPosition> _possibleDeclarationsOf(_TargetName name) => {
    for (final candidate in _candidates)
      if (candidate.symbol.kind == .constructor ||
          (candidate.isType || candidate.isTypeAlias) &&
              candidate.symbol.name == name.text)
        _positionOf(candidate),
  };

  /// The declaration named at [location], and the type that it belongs to when
  /// it is a constructor.
  Iterable<DeclarationPosition> _declarationsAt(Location location) sync* {
    final path = SourceIndex.pathOf(location.uri);
    final position = location.range.start;
    yield (path: path, name: position);
    if (_client.cachedOutline(.parse(location.uri)) case final unit?) {
      for (final type in unit.children) {
        for (final member in type.children) {
          // The name of `class C.named();` starts at the `.` in the outline,
          // and after it in [location].
          if (member.element case OutlineElement(
            kind: .constructor,
            range: final name?,
          ) when name.contains(position)) {
            yield (path: path, name: name.start);
            yield (path: path, name: type.element.range!.start);
          }
        }
      }
    }
  }

  /// The name of the class that has the constructors of the mixin application
  /// class named at [location], or `null` when [location] names anything else.
  /// For `class Mix = Base with M;`, that is `Base`, or its superclass when
  /// `Base` is a mixin application class too.
  Future<Location?> _superclassOf(Location location) async {
    // Invalid code can have a cycle of superclasses.
    final seen = <Location>{};
    var type = location;
    while (seen.add(type)) {
      final path = SourceIndex.pathOf(type.uri);
      final start = _sources.offsetOf(path, type.range.start);
      final match = start?.let(
        (start) => _mixinApplication.matchAsPrefix(_code[path], start),
      );
      if (match == null) {
        break;
      }
      final definitions = await _client.definition(
        .parse(type.uri),
        _sources.positionOf(path, match.end),
      );
      type = definitions.firstOrNull ?? type;
    }
    return type == location ? null : type;
  }

  /// The constructors of the class named at [type] that have no name or one of
  /// [names].
  Iterable<DeclarationPosition> _constructorsOf(
    Location type,
    Set<String> names,
  ) => _candidates
      .where(
        (candidate) =>
            candidate.symbol.kind == .constructor &&
            candidate.path == SourceIndex.pathOf(type.uri) &&
            candidate.containerSymbol!.selectionRange.contains(
              type.range.start,
            ) &&
            {
              'new',
              ...names,
            }.contains(candidate.symbol.declarationName(candidate.container)),
      )
      .map(_positionOf);

  static DeclarationPosition _positionOf(Candidate candidate) =>
      (path: candidate.path, name: candidate.symbol.selectionRange.start);
}
