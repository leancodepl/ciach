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
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/source/arguments.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, Range;

/// A function, method or constructor whose body never reads `parameters`,
/// with every call of it.
typedef UnreadParameters = ({
  Candidate owner,
  List<SemanticToken> parameters,
  List<Location> calls,
});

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
    required ReferenceFetch fetch,
    required ConditionalImports conditionalImports,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _conditionalImports = conditionalImports,
       _concurrency = concurrency;

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final ConditionalImports _conditionalImports;
  final int _concurrency;

  /// The parameters that a constructor of a subclass passes on as `super.x`.
  final _suppliedBySubclass = <SemanticToken>{};

  /// Fetches what [cutsOf] needs for [functions]: the syntax nodes of their
  /// parameter lists and of the arguments of their calls, and the `super.x`
  /// parameters that refer to theirs, which [functionCalls] finds.
  Future<void> fetchSyntax(
    LspClient client,
    FunctionCalls functionCalls,
    List<UnreadParameters> functions,
  ) async {
    final removable = functions
        .where((f) => _hasOnlyKnownCalls(f.owner))
        .toList();
    await mapPooled(
      [
        for (final (:owner, :parameters, calls: _) in removable)
          if (owner.symbol.kind == .constructor)
            for (final parameter in parameters) (owner, parameter),
      ],
      _concurrency,
      (entry) async {
        final (owner, parameter) = entry;
        final refs = await functionCalls.referencesToParameter(
          owner,
          parameter,
        );
        if (refs?.any(_sources.isSuperParameter) ?? true) {
          _suppliedBySubclass.add(parameter);
        }
      },
    );
    await _fetch.fetchArguments(client, [
      for (final function in removable) ...function.calls,
    ]);
    await _fetch.fetchSelectionRangesAt(client, [
      for (final (:owner, :parameters, calls: _) in removable)
        if (_parameterListOf(owner, parameters) case final list?)
          ..._sources.tokenStartsIn(owner.path, list),
    ]);
  }

  /// Returns the text to delete for each of the parameters of [function] that
  /// `--remove` deletes. A parameter that a call outside [scannedPaths]
  /// passes stays, and so does one that the doc comment links to, such as
  /// `[level]`, that a subclass passes on as `super.x`, or whose argument at
  /// some call isn't a literal, a parameter or a constant expression.
  Map<SemanticToken, ParameterCut> cutsOf(
    UnreadParameters function,
    String rootPath,
    Set<String> scannedPaths,
  ) {
    final (:owner, :parameters, :calls) = function;
    final path = owner.path;
    final list = _parameterListOf(owner, parameters);
    final entries = list?.let(
      (list) => _sources.entriesOf(path, list, isParameterList: true),
    );
    if (!_hasOnlyKnownCalls(owner) ||
        list == null ||
        entries == null ||
        !calls.every(
          (call) => scannedPaths.contains(SourceIndex.pathOf(call.uri)),
        )) {
      return const {};
    }
    final entryOf = {
      for (final parameter in parameters)
        parameter: entries.indexWhere((e) => e.range.contains(parameter.start)),
    };
    final arguments = _sources.argumentsOfAll(calls);
    if (arguments == null) {
      return const {};
    }
    // The index of each parameter's argument at each call, or `null` when the
    // call passes none.
    int? argumentOf(SemanticToken parameter, Arguments call) =>
        entries[entryOf[parameter]!].isNamed
        ? call.named[parameter.text]
        : call.positional.elementAtOrNull(entryOf[parameter]!);
    final removed = parameters.where((parameter) {
      final linked = _sources
          .leadingMetadata(path, owner.outline)
          .any((t) => t.type == 'parameter' && t.text == parameter.text);
      return !linked &&
          !_suppliedBySubclass.contains(parameter) &&
          !_namesInferredTypeParameter(
            owner,
            list,
            entries[entryOf[parameter]!].range,
          ) &&
          arguments.every(
            (call) =>
                argumentOf(parameter, call)?.let(
                  (i) => _hasNoSideEffect(call.path, call.entries[i].range),
                ) ??
                true,
          );
    }).toList();
    if (removed.isEmpty) {
      return const {};
    }
    final parameterCuts = removalRanges(list, entries, {
      for (final parameter in removed) entryOf[parameter]!,
    });
    final argumentCuts = [
      for (final call in arguments)
        removalRanges(call.list, call.entries, {
          for (final parameter in removed) ?argumentOf(parameter, call),
        }),
    ];
    return {
      for (final parameter in removed)
        parameter: (
          cut: parameterCuts[entryOf[parameter]!]!.toDeclarationRange,
          arguments: [
            for (final (i, call) in arguments.indexed)
              if (argumentOf(parameter, call) case final argument?)
                _argumentRemoval(
                  call,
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
          !_sources.isCallableThroughDynamic(owner) ||
              (isPrivateName(owner.symbol.name) &&
                  _hasNoDynamicCallInFile(owner)),
        _ => false,
      };

  /// Whether another variant of a conditional import can hold a namesake of
  /// [owner] that the same calls run. No other library can call a private
  /// function, method or named constructor.
  bool _sharesCallsWithVariants(Candidate owner) =>
      _conditionalImports.contains(owner.path) &&
      !(isPrivateName(owner.symbol.name) &&
          owner.symbol.name != owner.container);

  /// Whether the file of [owner], a private method, holds no call of it
  /// through `dynamic`, such as `d._store(1)`. Only its library can call it. A
  /// library with parts fails, because a part can hold such a call too.
  bool _hasNoDynamicCallInFile(Candidate owner) =>
      _sources
          .semanticTokens(owner.path)
          ?.none(
            (t) =>
                t.isKeywordNamed('part') || t.isDynamicUseOf(owner.symbol.name),
          ) ??
      false;

  Range? _parameterListOf(Candidate owner, List<SemanticToken> parameters) =>
      parameters.firstOrNull?.let(
        (first) => _sources.parameterListOf(owner.path, owner.outline, first),
      );

  /// Whether the value of [argument] in [path] can't have a side effect: it
  /// is a literal, such as `1`, `-1`, `'a'`, `true` or `null`, a parameter,
  /// or a constant expression, such as `const Duration(seconds: 1)`.
  bool _hasNoSideEffect(String path, Range argument) {
    final label = _sources.labelOf(path, argument);
    final tokens = _sources
        .semanticTokens(path)
        ?.between(argument.start, argument.end)
        .skip(label == null ? 0 : 1)
        .toList();
    final value = tokens?.firstOrNull;
    final valueStart = value?.start.let(
      (start) => _sources.offsetOf(path, start),
    );
    final from = _sources.offsetOf(
      path,
      label?.let((label) => .new(line: label.line, character: label.end)) ??
          argument.start,
    );
    if (value == null || valueStart == null || from == null) {
      return false;
    }
    // Only the `:` of a named argument, and the `-` of a negative number,
    // such as `-1`, stand before the value's first token.
    final colon = label == null ? '' : ':';
    final before = _sources
        .content(path)
        .substring(from, valueStart)
        .split('')
        .where((char) => char.trim().isNotEmpty)
        .join();
    if (before != colon && !(before == '$colon-' && value.type == 'number')) {
      return false;
    }
    return switch (value) {
      SemanticToken(isKeyword: true, text: 'const') => _isConstantExpression(
        path,
        value,
        argument.end,
      ),
      _ =>
        tokens!.length == 1 &&
            Position(line: value.line, character: value.end) == argument.end &&
            _isLiteralOrParameter(value),
    };
  }

  /// Whether the `const` at [keyword] in [path] starts a constant creation or
  /// literal that ends at [end], as `const Duration(seconds: 1)` does. The
  /// call in `const Logger().next()` starts at the `const` too, so only the
  /// smallest node that holds more than the keyword counts.
  bool _isConstantExpression(String path, SemanticToken keyword, Position end) {
    final keywordEnd = Position(line: keyword.line, character: keyword.end);
    var node = _sources.selectionRangeAt(path, keyword.start);
    while (node != null && node.range.end == keywordEnd) {
      node = node.parent;
    }
    return node != null &&
        node.range.start == keyword.start &&
        node.range.end == end;
  }

  static bool _isLiteralOrParameter(SemanticToken token) => switch (token) {
    SemanticToken(type: 'number' || 'string' || 'boolean') ||
    SemanticToken(isKeyword: true, text: 'null') => true,
    SemanticToken(type: 'parameter', :final modifiers) => modifiers.isEmpty,
    _ => false,
  };

  CoupledRemoval _argumentRemoval(
    Arguments call,
    int argument,
    Range cut,
    String rootPath,
  ) {
    final range = call.entries[argument].range.toDeclarationRange;
    return (
      filePath: relativePosix(call.path, rootPath),
      kind: parameterKind,
      range: range,
      fullRange: range,
      cut: cut.toDeclarationRange,
    );
  }
}
