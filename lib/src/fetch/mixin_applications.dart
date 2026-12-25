/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Finds the uses of a constructor through a mixin application class.
///
/// `class Mix = Base with M;` copies the constructors of `Base`, so `Mix(1)`
/// uses the constructor `Base(int x)`. The analysis server reports that use
/// only when the file also names `Base`, and it never reports the use by a
/// subclass of `Mix`.
library;

import 'dart:io';

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// The start of a declaration that can be a mixin application class, such as
/// `class Mix = Base with M;`, or a type alias, which its superclass can be:
/// the keyword and the name. The outline has no superclasses, so this reads the
/// text.
///
/// Matches the keyword instead of looking behind the name for it: a lookbehind
/// scans a long blanked comment again from each of its characters.
final _declaration = RegExp(
  r'(?<before>\b(?<keyword>class|typedef)\s+)(?<name>[\w$]+)\s*',
);

/// What follows the name and the type parameters, up to the name of the
/// superclass or of the aliased type.
final _beforeSuperclass = RegExp(r'\s*=\s*(?:[\w$]+\s*\.\s*)?(?=[\w$])');

/// The `.named` of `Mix.named` or `Mix<int>.named`, after `Mix`.
final _constructorName = RegExp(r'\s*(?:<[\w$\s,.?<>]*>)?\s*\.\s*[\w$]');

/// A member that code reads from `super`, such as the constructor in
/// `Sub() : super.named();`.
final _superMember = RegExp(r'(?<before>\bsuper\s*\.\s*)(?<name>[\w$]+)');

const _unresolvedUses =
    'Could not find how a mixin application class is used; the constructors it may copy are kept.';

/// A mixin application class or a type alias, and the offset at which the name
/// of its superclass or of the aliased type starts.
typedef _Declaration = ({Location name, bool isClass, int superclassStart});

/// Finds the superclasses of mixin application classes, and the uses of
/// constructors through those classes.
final class MixinApplications {
  MixinApplications({
    required LspClient client,
    required SourceIndex sources,
    required List<Candidate> candidates,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _concurrency = concurrency,
       _constructors = candidates
           .where((candidate) => candidate.symbol.kind == .constructor)
           .toList();

  final LspClient _client;
  final SourceIndex _sources;
  final int _concurrency;
  final List<Candidate> _constructors;

  /// The mixin application classes and the type aliases in each file.
  late final _declarations = CachedMap<String, List<_Declaration>>((path) {
    final code = _sources.codeWithoutComments(path);
    return [
      for (final match in _declaration.allMatches(code))
        if (code.startsWith('<', match.end)
                ? bracketsEnd(code, match.end)
                : match.end
            case final end?)
          if (_beforeSuperclass.matchAsPrefix(code, end) case final before?)
            (
              name: _nameIn(path, match),
              isClass: match.namedGroup('keyword') == 'class',
              superclassStart: before.end,
            ),
    ];
  });

  /// Returns the uses of constructors through the mixin application classes in
  /// the files at [paths], by the position of the constructor.
  ///
  /// When a request about such a class fails, the class counts as a use of
  /// every constructor.
  Future<Map<DeclarationPosition, List<Location>>> usesIn(
    Iterable<String> paths,
  ) async {
    final classes = [
      for (final path in paths)
        if (_sources.content(path).contains('with'))
          for (final declaration in _declarations[path])
            if (declaration.isClass) declaration.name,
    ];
    final usesByClass = await mapPooled(classes, _concurrency, (name) async {
      try {
        return await _usesThrough(name);
      } on LspRequestException catch (e) {
        recordProblem(
          _unresolvedUses,
          e,
          path: SourceIndex.pathOf(name.uri),
          position: name.range.start,
          name: _sources.textOf(SourceIndex.pathOf(name.uri), name.range),
        );
        return {
          for (final constructor in _constructors)
            constructor.namePosition: [name],
        };
      }
    });
    return usesByClass.fold<Map<DeclarationPosition, List<Location>>>(
      {},
      (all, uses) => mergeMaps(all, uses, value: (a, b) => [...a, ...b]),
    );
  }

  /// The uses of constructors through the mixin application class named at
  /// [name].
  Future<Map<DeclarationPosition, List<Location>>> _usesThrough(
    Location name,
  ) async {
    final superclass = await superclassOf(name);
    if (superclass == null) {
      return const {};
    }
    final constructors = constructorsOf(superclass).toList();
    if (constructors.isEmpty) {
      return const {};
    }
    final references = await _referencesTo(name, {});
    final unnamedUses = references.where(_mayUseUnnamedConstructor).toList();
    // A subclass can name a constructor only in a file that names its
    // superclass.
    final superMembers = {
      for (final reference in references) SourceIndex.pathOf(reference.uri),
    }.expand(_superMembersIn).toList();
    return {
      for (final constructor in constructors)
        if (switch (constructor.symbol.declarationName(constructor.container)) {
              'new' => unnamedUses,
              final constructorName => [
                for (final (:name, :use) in superMembers)
                  if (name == constructorName) use,
              ],
            }
            case final uses when uses.isNotEmpty)
          constructor.namePosition: uses,
    };
  }

  /// The names after `super.` in the file at [path].
  Iterable<({String name, Location use})> _superMembersIn(String path) =>
      _superMember
          .allMatches(_sources.codeWithoutComments(path))
          .map(
            (match) =>
                (name: match.namedGroup('name')!, use: _nameIn(path, match)),
          );

  /// The references to the type named at [name] and to its type aliases.
  /// [seen] has the types whose references are already found.
  Future<Set<Location>> _referencesTo(Location name, Set<Location> seen) async {
    if (!seen.add(name)) {
      return const {};
    }
    final references = await _client.references(
      .parse(name.uri),
      name.range.start,
    );
    return {
      ...references,
      for (final reference in references)
        if (_declarationWithSuperclass(reference) case (
          isClass: false,
          name: final alias,
          superclassStart: _,
        ))
          ...await _referencesTo(alias, seen),
    };
  }

  /// Whether [reference], which names a mixin application class or an alias of
  /// it, may use the unnamed constructor. A named constructor after it is
  /// another one; the server itself finds `Mix.new`. The declaration of a mixin
  /// application class uses none, because its own uses count instead.
  bool _mayUseUnnamedConstructor(Location reference) {
    if (_declarationWithSuperclass(reference)?.isClass ?? false) {
      return false;
    }
    final path = SourceIndex.pathOf(reference.uri);
    final end = _sources.offsetOf(path, reference.range.end);
    return end == null ||
        !_sources.codeWithoutComments(path).startsWith(_constructorName, end);
  }

  /// The mixin application class whose superclass, or the type alias whose
  /// type, [reference] names.
  _Declaration? _declarationWithSuperclass(Location reference) {
    final path = SourceIndex.pathOf(reference.uri);
    final start = _sources.offsetOf(path, reference.range.start);
    return _declarations[path].firstWhereOrNull(
      (declaration) => declaration.superclassStart == start,
    );
  }

  /// The name of the class that has the constructors of the mixin application
  /// class named at [location], or `null` when [location] names anything else.
  /// For `class Mix = Base with M;`, that is `Base`, or its superclass when
  /// `Base` is a mixin application class too.
  Future<Location?> superclassOf(Location location) async {
    // Invalid code can have a cycle of superclasses.
    final seen = <Location>{};
    var type = location;
    while (seen.add(type)) {
      final path = SourceIndex.pathOf(type.uri);
      final declaration = _declarations[path].firstWhereOrNull(
        (declaration) => declaration.name.range.start == type.range.start,
      );
      if (declaration == null) {
        break;
      }
      final definitions = await _client.definition(
        .parse(type.uri),
        _sources.positionOf(path, declaration.superclassStart),
      );
      type = definitions.firstOrNull ?? type;
    }
    return type == location ? null : type;
  }

  /// The constructors of the class named at [type].
  Iterable<Candidate> constructorsOf(Location type) => _constructors.where(
    (candidate) =>
        candidate.path == SourceIndex.pathOf(type.uri) &&
        candidate.containerSymbol!.selectionRange.contains(type.range.start),
  );

  /// The location of the `name` group of [match], which follows its `before`
  /// group.
  Location _nameIn(String path, RegExpMatch match) {
    final start = match.start + match.namedGroup('before')!.length;
    return _locationOf(path, start, start + match.namedGroup('name')!.length);
  }

  Location _locationOf(String path, int start, int end) => .new(
    uri: File(path).uri.toString(),
    range: .new(
      start: _sources.positionOf(path, start),
      end: _sources.positionOf(path, end),
    ),
  );
}
