/*
 * AI-Provenance:
 *   harness: Claude Code
 */

/// Finds what redirecting factories, such as `factory Shape() = Circle;`, use.
///
/// The reference search of the analysis server skips a file that names
/// `Circle` only there, so `Circle` and its constructor would look unused.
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
import 'package:ciach/src/util/concurrency.dart';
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

/// The name in the declaration of a mixin application class, such as `Mix` in
/// `class Mix = Base with M;`, and what follows up to the `=`.
final _mixinApplication = RegExp(r'(?<=\bclass\s+)[\w$]+\s*(?:<[^;]*>)?\s*=');

const _unresolvedTarget =
    'Could not resolve the target of a redirecting factory; the declarations it may name are kept.';

/// Returns the places in the files at [paths] where redirecting factories name
/// each class, constructor and type alias, by the position of its declaration.
///
/// When the request to resolve a name fails, the name counts as a use of each of
/// [candidates] that it may name.
Future<Map<DeclarationPosition, List<Location>>> findRedirectUses({
  required LspClient client,
  required SourceIndex sources,
  required Iterable<String> paths,
  required List<Candidate> candidates,
  required int concurrency,
}) async {
  final names = [
    for (final path in paths)
      if (sources.content(path).contains('factory'))
        ..._targetNames(sources, path),
  ];
  final declarations = await mapPooled(
    names,
    concurrency,
    (name) => _declarationsOf(client, sources, candidates, name),
  );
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
Iterable<_TargetName> _targetNames(SourceIndex sources, String path) sync* {
  final code = stripComments(sources.content(path));
  for (final target in _target.allMatches(code)) {
    final names = _identifier.allMatches(target[0]!).toList();
    final targetNames = {for (final name in names) name[0]!};
    for (final name in names) {
      yield (
        path: path,
        text: name[0]!,
        range: .new(
          start: sources.positionOf(path, target.start + name.start),
          end: sources.positionOf(path, target.start + name.end),
        ),
        targetNames: targetNames,
      );
    }
  }
}

/// The declarations that [name] uses.
Future<Set<DeclarationPosition>> _declarationsOf(
  LspClient client,
  SourceIndex sources,
  List<Candidate> candidates,
  _TargetName name,
) async {
  final resolved = await _definitionsOf(client, name);
  final isResolved = resolved != null;
  final definitions = resolved ?? const <Location>[];
  final isMixinApplication = definitions.any(
    (location) => _isMixinApplication(sources, location),
  );
  // A mixin application class has no constructors in the source. The target
  // uses the constructor of its superclass with the same name, or without one.
  bool mayBeConstructor(Candidate constructor) =>
      !isResolved ||
      isMixinApplication &&
          {
            'new',
            ...name.targetNames,
          }.contains(constructor.symbol.declarationName(constructor.container));
  return {
    for (final definition in definitions)
      ..._declarationsAt(client, definition),
    for (final candidate in candidates)
      if (candidate.symbol.kind == .constructor
          ? mayBeConstructor(candidate)
          // The server looks through a type alias, so it never answers with
          // one.
          : (candidate.isTypeAlias || !isResolved && candidate.isType) &&
                candidate.symbol.name == name.text)
        (path: candidate.path, name: candidate.symbol.selectionRange.start),
  };
}

/// Whether [location] is the name of a mixin application class, such as
/// `class Mix = Base with M;`.
bool _isMixinApplication(SourceIndex sources, Location location) {
  final path = SourceIndex.pathOf(location.uri);
  final start = sources.offsetOf(path, location.range.start);
  return start != null &&
      _mixinApplication.matchAsPrefix(
            stripComments(sources.content(path)),
            start,
          ) !=
          null;
}

/// The definitions of [name], none for a word such as `dynamic`, or `null` when
/// the request fails.
Future<List<Location>?> _definitionsOf(
  LspClient client,
  _TargetName name,
) async {
  try {
    return await client.definition(File(name.path).uri, name.range.start);
  } on LspRequestException catch (e) {
    recordProblem(
      _unresolvedTarget,
      e,
      path: name.path,
      position: name.range.start,
      name: name.text,
    );
    return null;
  }
}

/// The declaration named at [location], and the type that it belongs to when it
/// is a constructor.
Iterable<DeclarationPosition> _declarationsAt(
  LspClient client,
  Location location,
) sync* {
  final path = SourceIndex.pathOf(location.uri);
  final position = location.range.start;
  yield (path: path, name: position);
  if (client.cachedOutline(.parse(location.uri)) case final unit?) {
    for (final type in unit.children) {
      for (final member in type.children) {
        // The name of `class C.named();` starts at the `.` in the outline, and
        // after it in [location].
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
