/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position;

const _unreportedParameter =
    'Could not find what passes this parameter; it is not reported.';

/// A function, method or constructor with some of its optional parameters,
/// and with every call of it that has a reference.
typedef OptionalParameters = ({
  Candidate owner,
  List<OptionalParameter> parameters,
  List<Location> calls,
});

/// Finds the optional parameters that no call passes, so that they always
/// have their default value.
///
/// A parameter is left out when a call may pass it that ciach can't see or
/// can't read: a call through `dynamic`, a call of another variant of a
/// conditional import, or a call whose arguments the server doesn't tell
/// apart. A function that nothing calls has none of these parameters, because
/// something else must be using it.
final class UnsuppliedParameters {
  UnsuppliedParameters({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required ConditionalImports conditionalImports,
    required String analysisRoot,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _conditionalImports = conditionalImports,
       _analysisRoot = analysisRoot,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final ConditionalImports _conditionalImports;
  final String _analysisRoot;
  final int _concurrency;

  late final _analyzedFiles = scanPackageTree(_analysisRoot).dartFiles;

  /// Whether an analyzed file uses each name through `dynamic`.
  late final _isUsedThroughDynamic = CachedMap<String, Future<bool>>(
    _findDynamicUse,
  );

  /// Returns, for each of [functions], those of its parameters that no call
  /// passes.
  Future<List<List<OptionalParameter>>> among(
    List<OptionalParameters> functions,
  ) async {
    final checked = functions.where(_hasReadableCalls).toSet();
    await _fetch.fetchArguments(_client, [
      for (final function in checked) ...function.calls,
    ]);
    return await mapPooled(
      functions,
      _concurrency,
      (function) async =>
          checked.contains(function) ? await _unsupplied(function) : const [],
    );
  }

  bool _hasReadableCalls(OptionalParameters function) =>
      function.calls.isNotEmpty &&
      // The callers of a conditional import resolve to one of its variants, so
      // the others have no references.
      !_conditionalImports.contains(function.owner.path);

  Future<List<OptionalParameter>> _unsupplied(
    OptionalParameters function,
  ) async {
    final (:owner, :parameters, :calls) = function;
    final arguments = [for (final call in calls) ?_sources.argumentsOf(call)];
    if (arguments.length != calls.length) {
      return const [];
    }
    final unsupplied = parameters
        .where(
          (parameter) => arguments.none(
            (call) => parameter.isNamed
                ? call.named.containsKey(parameter.name.text)
                : call.positional.length > parameter.index,
          ),
        )
        .toList();
    if (unsupplied.isEmpty) {
      return const [];
    }
    if (owner.symbol.kind == .constructor) {
      return [
        for (final parameter in unsupplied)
          if (!await _isOnlyPassedToSuper(owner, parameter) &&
              !await _isSuppliedBySubclass(owner, parameter))
            parameter,
      ];
    }
    return owner.symbol.kind == .method &&
            _sources.isCallableThroughDynamic(owner) &&
            await _isUsedThroughDynamic[owner.symbol.name]
        ? const []
        : unsupplied;
  }

  /// Whether the constructor [owner] does nothing with [parameter] but pass it
  /// to `super(…)`, as in `Button({Key? key}) : super(key: key)`. It is the
  /// long form of `super.key`, which is never reported either.
  Future<bool> _isOnlyPassedToSuper(
    Candidate owner,
    OptionalParameter parameter,
  ) async {
    final reads = _sources
        .readsOf(owner.path, owner.outline.codeRange, parameter.name)!
        .toList();
    await _fetch.fetchSelectionRangesAt(_client, [
      for (final read in reads) (path: owner.path, position: read.start),
    ]);
    return reads.isNotEmpty &&
        reads.every((read) => _sources.isPassedToSuper(owner.path, read));
  }

  /// Whether a constructor of a subclass passes [parameter] of the
  /// constructor [owner] on as `super.x`, which is no argument of a call. A
  /// failed request counts as yes.
  Future<bool> _isSuppliedBySubclass(
    Candidate owner,
    OptionalParameter parameter,
  ) async {
    final Position start = parameter.name.start;
    try {
      final refs = await _client.references(owner.uri, start);
      await _fetch.semanticTokensFor(_client, [refs]);
      return refs.any(_sources.isSuperParameter);
    } on LspRequestException catch (e) {
      recordProblem(
        _unreportedParameter,
        e,
        path: owner.path,
        position: start,
        name: parameter.name.text,
      );
      return true;
    }
  }

  /// Whether one of the analyzed files uses a member named [name] through
  /// `dynamic`, as `d.save()` does. The server marks such a name as a
  /// `source` token.
  Future<bool> _findDynamicUse(String name) async {
    final tokens = await mapPooled(
      _analyzedFiles
          .where((path) => _sources.content(path).contains(name))
          .toList(),
      _concurrency,
      (path) => _sources.semanticTokensOf(_client, path),
    );
    return tokens.flattened.any((t) => t.type == 'source' && t.text == name);
  }
}
