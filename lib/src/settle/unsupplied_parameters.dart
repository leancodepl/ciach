/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/lsp/outline.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// Finds the optional parameters that no call passes, so that they always
/// have their default value.
///
/// A parameter is left out when a call through `dynamic`, which ciach can't
/// see, may pass it. A function that nothing calls has none of these
/// parameters, because something else must be using it.
final class UnsuppliedParameters {
  UnsuppliedParameters({
    required SourceIndex sources,
    required FunctionCalls functionCalls,
    required DynamicUses dynamicUses,
    required int concurrency,
  }) : _sources = sources,
       _functionCalls = functionCalls,
       _dynamicUses = dynamicUses,
       _concurrency = concurrency;

  final SourceIndex _sources;
  final FunctionCalls _functionCalls;
  final DynamicUses _dynamicUses;
  final int _concurrency;

  /// Returns [functions], each with only those of its parameters that no call
  /// passes.
  Future<List<CalledFunction>> among(List<CalledFunction> functions) async {
    final called = functions.where((f) => f.calls.isNotEmpty).toList();
    return await mapPooled(
      called,
      _concurrency,
      (function) async => (
        owner: function.owner,
        list: function.list,
        parameters: await _unsupplied(function),
        calls: function.calls,
      ),
    );
  }

  Future<List<Parameter>> _unsupplied(CalledFunction function) async {
    final (:owner, list: _, :parameters, :calls) = function;
    final unsupplied = parameters
        .where(
          (parameter) =>
              calls.every((call) => call.argumentOf(parameter) == null),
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
  /// [owner] only passes it to the superclass. A failed request counts as yes.
  ///
  /// The constructors in [redirecting] pass their own parameter to this one.
  Future<bool> _isPassedBetweenConstructors(
    Candidate owner,
    Parameter parameter, {
    Set<Outline> redirecting = const {},
  }) async {
    final path = owner.path;
    final reads = _sources
        .readsOf(path, _sources.parameterScopeOf(owner), parameter.name)!
        .toList();
    final mayReachSuper = reads.any(
      (read) =>
          _sources.isPassedToSuper(path, read) ||
          _redirectionOf(owner, read) != null,
    );
    if (!mayReachSuper &&
        (redirecting.isNotEmpty || !await _functionCalls.hasSubtypes(owner))) {
      return false;
    }
    final refs = await _functionCalls.referencesToParameter(
      owner,
      parameter.name,
    );
    return refs == null ||
        await _areOnlyPassedToSuper(owner, reads, refs, redirecting);
  }

  /// Whether the constructor [owner] does nothing with a parameter but pass it
  /// to `super(…)`, as in `Button({Key? key}) : super(key: key)`, or to a
  /// `this(…)` that passes it to the superclass. It is the long form of
  /// `super.key`, which is never reported either.
  ///
  /// The references [refs] to the parameter tell its [reads] from those of
  /// another parameter with its name in the class body.
  Future<bool> _areOnlyPassedToSuper(
    Candidate owner,
    List<SemanticToken> reads,
    List<Location> refs,
    Set<Outline> redirecting,
  ) async {
    final path = owner.path;
    final referenced = {
      for (final ref in refs)
        if (SourceIndex.pathOf(ref.uri) == path) ref.range.start,
    };
    final ownReads = reads.where((read) => referenced.contains(read.start));
    for (final read in ownReads) {
      if (!_sources.isPassedToSuper(path, read) &&
          !await _isRedirectedToSuper(owner, read, redirecting)) {
        return false;
      }
    }
    return ownReads.isNotEmpty;
  }

  /// Whether [owner] passes the [read] of its parameter to a `this(…)` whose
  /// constructor only passes it to the superclass.
  Future<bool> _isRedirectedToSuper(
    Candidate owner,
    SemanticToken read,
    Set<Outline> redirecting,
  ) async {
    final target = _redirectionOf(owner, read);
    // Constructors that redirect to each other don't compile, but a scan of
    // them must end.
    if (target == null || redirecting.contains(target.constructor)) {
      return false;
    }
    final (:constructor, :parameter) = target;
    return switch (parameter.kind) {
      .superParameter => true,
      .field => false,
      .plain => await _isPassedBetweenConstructors(
        .new(
          path: owner.path,
          symbol: constructor.symbol,
          outline: constructor,
          parent: owner.parent,
        ),
        parameter,
        redirecting: {...redirecting, owner.outline},
      ),
    };
  }

  ({Outline constructor, Parameter parameter})? _redirectionOf(
    Candidate owner,
    SemanticToken read,
  ) => _sources.redirectionOf(owner.path, owner.parent!.outline, read);
}
