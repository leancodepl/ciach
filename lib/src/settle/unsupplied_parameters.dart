/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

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
/// can't read: a call through `dynamic`, or a call whose arguments the server
/// doesn't tell apart. A function that nothing calls has none of these
/// parameters, because something else must be using it.
final class UnsuppliedParameters {
  UnsuppliedParameters({
    required LspClient client,
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required FunctionCalls functionCalls,
    required DynamicUses dynamicUses,
    required int concurrency,
  }) : _client = client,
       _sources = sources,
       _fetch = fetch,
       _functionCalls = functionCalls,
       _dynamicUses = dynamicUses,
       _concurrency = concurrency;

  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final FunctionCalls _functionCalls;
  final DynamicUses _dynamicUses;
  final int _concurrency;

  /// Returns [functions], each with only those of its parameters that no call
  /// passes.
  Future<List<OptionalParameters>> among(
    List<OptionalParameters> functions,
  ) async {
    final called = functions.where((f) => f.calls.isNotEmpty).toList();
    await _fetch.fetchArgumentLists(_client, [
      for (final function in called) ...function.calls,
    ]);
    final passing = [
      for (final function in called)
        (function: function, calls: _callsThatMayPassAny(function)),
    ];
    await _fetch.fetchArguments(
      _client,
      passing.expand((e) => e.calls).toList(),
    );
    return await mapPooled(passing, _concurrency, (e) async {
      final (:function, :calls) = e;
      return (
        owner: function.owner,
        parameters: await _unsupplied(function, calls),
        calls: function.calls,
      );
    });
  }

  /// The calls of [function] that may pass one of its parameters. A call
  /// passes none of them when they are all named and the text of its arguments
  /// contains none of their names, so the syntax of those arguments isn't
  /// needed.
  List<Location> _callsThatMayPassAny(OptionalParameters function) {
    final (owner: _, :parameters, :calls) = function;
    if (!parameters.every((parameter) => parameter.isNamed)) {
      return calls;
    }
    return calls.where((call) {
      final arguments = _sources
          .argumentListOf(call)
          ?.let((list) => _sources.textOf(SourceIndex.pathOf(call.uri), list));
      return arguments == null ||
          parameters.any((parameter) => arguments.contains(parameter.label));
    }).toList();
  }

  /// The parameters of [function] that none of its calls passes. [calls] are
  /// the ones that may pass any of them.
  Future<List<OptionalParameter>> _unsupplied(
    OptionalParameters function,
    List<Location> calls,
  ) async {
    final (:owner, :parameters, calls: _) = function;
    final arguments = _sources.argumentsOfAll(calls);
    if (arguments == null) {
      return const [];
    }
    final unsupplied = parameters
        .where(
          (parameter) => arguments.none(
            (call) => parameter.isNamed
                ? call.named.containsKey(parameter.label)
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
          if (!await _isPassedBetweenConstructors(owner, parameter)) parameter,
      ];
    }
    return owner.symbol.kind == .method &&
            _sources.isUsableThroughDynamic(owner) &&
            await _dynamicUses.hasUseOf(owner.symbol.name)
        ? const []
        : unsupplied;
  }

  /// Whether a constructor of a subclass passes [parameter] of the
  /// constructor [owner] on as `super.x`, which is no argument of a call, or
  /// [owner] only passes it to `super(…)`. A failed request counts as yes.
  Future<bool> _isPassedBetweenConstructors(
    Candidate owner,
    OptionalParameter parameter,
  ) async {
    final refs = await _functionCalls.referencesToParameter(
      owner,
      parameter.name,
    );
    return refs == null || await _isOnlyPassedToSuper(owner, parameter, refs);
  }

  /// Whether the constructor [owner] does nothing with [parameter] but pass it
  /// to `super(…)`, as in `Button({Key? key}) : super(key: key)`. It is the
  /// long form of `super.key`, which is never reported either.
  ///
  /// The references [refs] to [parameter] tell its reads from those of another
  /// parameter with its name in the class body.
  Future<bool> _isOnlyPassedToSuper(
    Candidate owner,
    OptionalParameter parameter,
    List<Location> refs,
  ) async {
    final path = owner.path;
    final referenced = {
      for (final ref in refs)
        if (SourceIndex.pathOf(ref.uri) == path) ref.range.start,
    };
    final reads = _sources
        .readsOf(path, _sources.parameterScopeOf(owner), parameter.name)!
        .where((read) => referenced.contains(read.start))
        .toList();
    await _fetch.fetchSelectionRangesAt(_client, [
      for (final read in reads) (path: path, position: read.start),
    ]);
    return reads.isNotEmpty &&
        reads.every((read) => _sources.isPassedToSuper(path, read));
  }
}
