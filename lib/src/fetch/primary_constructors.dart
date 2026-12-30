/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Finds the superclass constructors that primary constructors call without
/// `super(…)`.
///
/// `class Sub() extends Base;` calls the constructor `Base()`. The analysis
/// server doesn't report that call.
library;

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/mixin_applications.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/source/constructor_syntax.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

const _unresolvedSuperclass =
    'Could not find the superclass of a class with a primary constructor; the constructors it may call are kept.';

/// Finds the uses of constructors by the primary constructors of subclasses.
final class PrimaryConstructors {
  PrimaryConstructors({
    required LspClient client,
    required SourceIndex sources,
    required MixinApplications mixinApplications,
    required List<Candidate> candidates,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _mixinApplications = mixinApplications,
       _concurrency = concurrency,
       _unnamedConstructors = {
         for (final candidate in candidates)
           if (candidate.symbol.kind == .constructor &&
               candidate.symbol.declarationName(candidate.container) == 'new')
             candidate.parent!.namePosition: candidate.namePosition,
       };

  final LspClient _client;
  final SourceIndex _sources;
  final MixinApplications _mixinApplications;
  final int _concurrency;

  /// The position of each unnamed constructor, by the position of its class.
  final Map<DeclarationPosition, DeclarationPosition> _unnamedConstructors;

  /// Returns the uses of unnamed constructors by the primary constructors in
  /// the files at [paths], by the position of the used constructor. Each use is
  /// at the name of the superclass in the `extends` clause.
  ///
  /// When the request for a superclass fails, its name counts as a use of every
  /// unnamed constructor, because it may be a type alias.
  Future<Map<DeclarationPosition, List<Location>>> usesIn(
    Iterable<String> paths,
  ) async {
    final superclasses = [
      for (final path in paths)
        if (_sources.content(path).contains('extends'))
          for (final name in implicitlyCalledSuperclassesIn(
            _sources.declarationsIn(path, null),
          ))
            _sources.locationOf(path, name),
    ];
    final constructors = await mapPooled(
      superclasses,
      _concurrency,
      _constructorsCalledThrough,
    );
    final uses = <DeclarationPosition, List<Location>>{};
    for (final (i, superclass) in superclasses.indexed) {
      for (final constructor in constructors[i]) {
        uses.putIfAbsent(constructor, () => []).add(superclass);
      }
    }
    return uses;
  }

  /// The unnamed constructors that a subclass may call when its `extends`
  /// clause names [superclass].
  Future<Iterable<DeclarationPosition>> _constructorsCalledThrough(
    Location superclass,
  ) async {
    final path = SourceIndex.pathOf(superclass.uri);
    final start = superclass.range.start;
    try {
      final definitions = await _client.definition(
        .parse(superclass.uri),
        start,
      );
      return [
        for (final definition in definitions)
          // The definition can be a type alias of the class.
          if (await _mixinApplications.superclassOf(definition) ?? definition
              case Location(:final uri, :final range))
            ?_unnamedConstructors[(
              path: SourceIndex.pathOf(uri),
              name: range.start,
            )],
      ];
    } on LspRequestException catch (e) {
      recordProblem(
        _unresolvedSuperclass,
        e,
        path: path,
        position: start,
        name: _sources.textOf(path, superclass.range),
      );
      return _unnamedConstructors.values;
    }
  }
}
