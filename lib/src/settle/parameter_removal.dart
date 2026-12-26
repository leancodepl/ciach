/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/declaration_tokens.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/side_effects.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position, Range;

/// The text that `--remove` deletes to remove a parameter: the parameter in
/// its list, and its argument at each call that passes one.
typedef ParameterCut = ({DeclarationRange cut, List<CoupledRemoval> arguments});

/// Decides which parameters that the body never reads `--remove` deletes, and
/// what it deletes with them.
///
/// A parameter is deleted with its argument at every call, so every call must
/// be known. A reference search never shows a call through `dynamic`, which
/// only an instance method can get, so an instance method needs a private
/// name, and its own library must hold no such call. An argument is deleted
/// only when it has no side effect, which deleting it would drop.
///
/// A parameter also stays when something other than a call needs it: a
/// constructor of a subclass that passes it on as `super.x`, or the other
/// variants of a conditional import, which share the calls.
final class ParameterRemoval {
  ParameterRemoval({
    required SourceIndex sources,
    required ConditionalImports conditionalImports,
    required int concurrency,
  }) : _sources = sources,
       _conditionalImports = conditionalImports,
       _concurrency = concurrency;

  final SourceIndex _sources;
  final ConditionalImports _conditionalImports;
  final int _concurrency;

  /// The parameters of constructors that no subclass passes on as `super.x`.
  final _suppliedOnlyByCalls = <SemanticToken>{};

  /// Finds which parameters of [functions] a subclass passes on as `super.x`,
  /// as [functionCalls] tells. [cutsOf] needs this.
  Future<void> findSuperParameters(
    FunctionCalls functionCalls,
    List<CalledFunction> functions,
  ) async {
    await mapPooled(
      [
        for (final (:owner, list: _, :parameters, calls: _) in functions)
          if (owner.symbol.kind == .constructor && _hasOnlyKnownCalls(owner))
            for (final parameter in parameters) (owner, parameter.name),
      ],
      _concurrency,
      (entry) async {
        final (owner, parameter) = entry;
        if (await functionCalls.referencesToParameter(owner, parameter) !=
            null) {
          _suppliedOnlyByCalls.add(parameter);
        }
      },
    );
  }

  /// Returns the text to delete for each of the parameters of [function] that
  /// `--remove` deletes. A parameter that a call outside [scannedPaths]
  /// passes stays, and so does one that the doc comment links to, such as
  /// `[level]`, that a subclass passes on as `super.x`, or whose argument at
  /// some call may have a side effect.
  Map<SemanticToken, ParameterCut> cutsOf(
    CalledFunction function,
    String rootPath,
    Set<String> scannedPaths,
  ) {
    final (:owner, :list, :parameters, :calls) = function;
    if (!_hasOnlyKnownCalls(owner) ||
        list.hasCommentBetween ||
        !calls.every(
          (call) =>
              scannedPaths.contains(call.list.path) &&
              !call.list.hasCommentBetween &&
              // A `///` comment documents a parameter, but not an argument.
              call.list.entries.every(
                (argument) => argument.first.comments.isEmpty,
              ),
        )) {
      return const {};
    }
    final removed = parameters.where((parameter) {
      final name = parameter.name;
      final linked = _sources
          .leadingMetadata(owner.path, owner.outline)
          .any((t) => t.type == 'parameter' && t.text == name.text);
      return !linked &&
          (owner.symbol.kind != .constructor ||
              _suppliedOnlyByCalls.contains(name)) &&
          !_namesInferredTypeParameter(
            owner,
            list.range,
            list.rangeOf(parameter.entry),
          ) &&
          calls.every(
            (call) =>
                call
                    .argumentOf(parameter)
                    ?.let(
                      (argument) =>
                          _sources.hasNoSideEffect(call.list.path, argument),
                    ) ??
                true,
          );
    }).toList();
    final parameterCuts = list.removalRanges({
      for (final parameter in removed) parameter.entry,
    });
    final argumentCuts = [
      for (final call in calls)
        call.list.removalRanges({
          for (final parameter in removed) ?call.argumentOf(parameter),
        }),
    ];
    return {
      for (final parameter in removed)
        parameter.name: (
          cut: parameterCuts[parameter.entry]!.toDeclarationRange,
          arguments: [
            for (final (i, call) in calls.indexed)
              if (call.argumentOf(parameter) case final argument?)
                _argumentRemoval(
                  call.list,
                  argument,
                  argumentCuts[i][argument]!,
                  rootPath,
                ),
          ],
        ),
    };
  }

  /// Whether the type of the parameter at [entry] in the parameter [list] of
  /// [owner] names a type parameter that a call can infer from the argument:
  /// one that [owner] declares or, for a constructor, one of its class.
  /// Removing the parameter could change the inferred type: without `value`,
  /// `Box(1)` for `Box<T>(T value)` creates a `Box<dynamic>`.
  bool _namesInferredTypeParameter(Candidate owner, Range list, Range entry) {
    final tokens = _sources.semanticTokens(owner.path)!;
    Iterable<String> typeParametersBetween(Position start, Position end) =>
        tokens
            .between(start, end)
            .where((t) => t.type == 'typeParameter')
            .map((t) => t.text);
    final named = typeParametersBetween(entry.start, entry.end);
    if (owner.symbol.kind == .constructor) {
      return named.isNotEmpty;
    }
    // A method's own type parameters, as `<T>` in `void m<T>(T x)`, sit
    // between its name and its parameter list.
    final own = typeParametersBetween(
      owner.symbol.selectionRange.end,
      list.start,
    ).toSet();
    return named.any(own.contains);
  }

  /// Whether a reference search finds every call of [owner], and those calls
  /// run no other function.
  bool _hasOnlyKnownCalls(Candidate owner) =>
      !_sharesCallsWithVariants(owner) &&
      switch (owner.symbol.kind) {
        .function || .constructor => true,
        .method =>
          !_sources.isUsableThroughDynamic(owner) ||
              (isPrivateName(owner.symbol.name) &&
                  _hasNoDynamicCallInFile(owner)),
        _ => false,
      };

  /// Whether another variant of a conditional import can hold a namesake of
  /// [owner] that the same calls run. No other library can call a private
  /// function, method or named constructor.
  bool _sharesCallsWithVariants(Candidate owner) =>
      _conditionalImports.contains(owner.path) && !owner.hasPrivateName;

  /// Whether the file of [owner], a private method, holds no call of it on a
  /// `dynamic` value. Only its library can call it. A library with parts
  /// fails, because a part can hold such a call.
  bool _hasNoDynamicCallInFile(Candidate owner) =>
      _sources
          .semanticTokens(owner.path)
          ?.none(
            (t) =>
                t.isKeywordNamed('part') || t.isDynamicUseOf(owner.symbol.name),
          ) ??
      false;

  CoupledRemoval _argumentRemoval(
    ListEntries list,
    TokenRange argument,
    Range cut,
    String rootPath,
  ) {
    final range = list.rangeOf(argument).toDeclarationRange;
    return (
      filePath: relativePosix(list.path, rootPath),
      kind: parameterKind,
      range: range,
      fullRange: range,
      cut: cut.toDeclarationRange,
    );
  }
}
