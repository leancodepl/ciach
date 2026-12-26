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
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/settle/parameter_removal.dart';
import 'package:ciach/src/settle/unsupplied_parameters.dart';
import 'package:ciach/src/source/list_entries.dart';
import 'package:ciach/src/source/parameter_markers.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';

/// A parameter list with the parameters in it that are never read, and the
/// optional ones that are.
typedef _ReportableParameters = ({
  ListEntries list,
  List<Parameter> unread,
  List<Parameter> optional,
});

/// Reports the parameters of a function, method or constructor that its body
/// never reads, and the optional ones that no call passes, when nothing else
/// fixes its signature: it isn't an override, nothing overrides it, and no
/// code tears it off.
final class UnusedParameters {
  UnusedParameters({
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required ConditionalImports conditionalImports,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _conditionalImports = conditionalImports,
       _concurrency = concurrency,
       _removal = .new(
         sources: sources,
         conditionalImports: conditionalImports,
         concurrency: concurrency,
       );

  static const hint = 'also remove its argument at every call';

  static const unsuppliedHint =
      'no call passes it: replace it with its default value';

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
  final ConditionalImports _conditionalImports;
  final int _concurrency;
  final ParameterRemoval _removal;

  /// Whether the parameters of [candidate] are reported: it is a function,
  /// method or constructor whose signature only its calls use, and not an
  /// override.
  bool reportsParametersOf(Candidate candidate) =>
      candidate.declaresReportableParameters &&
      _sources
          .leadingMetadata(candidate.path, candidate.outline)
          .none((t) => t.isAnnotationNamed('override'));

  /// Returns a finding for each parameter of [owners] that is never read, and
  /// for each optional one that no analyzed call passes. An owner that one of
  /// [findings] reports, alone or as part of an enclosing declaration, is left
  /// out.
  ///
  /// `--remove` deletes the never-read parameters that [ParameterRemoval]
  /// accepts, given the files in [scannedPaths]; the others are report-only.
  Future<List<UnusedDeclaration>> findings(
    LspClient client,
    List<Candidate> owners,
    List<UnusedDeclaration> findings,
    String rootPath, {
    required DynamicUses dynamicUses,
    required Set<String> scannedPaths,
  }) async {
    final reported = DeadSpans.of(findings, rootPath, withReportOnly: true);
    final live = owners
        .whereNot(
          (owner) =>
              reported.covers(owner.path, owner.symbol.selectionRange.start),
        )
        .toList();
    final reportable = [
      for (final owner in live)
        if (_reportableParameters(owner) case final parameters?
            when parameters.unread.isNotEmpty || parameters.optional.isNotEmpty)
          (owner: owner, parameters: parameters),
    ];
    final functionCalls = FunctionCalls(
      client: client,
      sources: _sources,
      fetch: _fetch,
    );
    final calls = await mapPooled(
      reportable,
      _concurrency,
      (function) => functionCalls.of(function.owner),
    );
    List<CalledFunction> functionsWith(
      List<Parameter> Function(_ReportableParameters parameters) select,
    ) => [
      for (final (i, (:owner, :parameters)) in reportable.indexed)
        if ((calls[i], select(parameters)) case (
          final calls?,
          final selected,
        ) when selected.isNotEmpty)
          (
            owner: owner,
            list: parameters.list,
            parameters: selected,
            calls: calls,
          ),
    ];
    final unread = functionsWith((parameters) => parameters.unread);
    await _removal.findSuperParameters(functionCalls, unread);
    final unsupplied = await UnsuppliedParameters(
      sources: _sources,
      functionCalls: functionCalls,
      dynamicUses: dynamicUses,
      concurrency: _concurrency,
    ).among(functionsWith((parameters) => parameters.optional));
    return [
      for (final function in unread)
        if (_removal.cutsOf(function, rootPath, scannedPaths) case final cuts)
          for (final parameter in function.parameters)
            _finding(function, parameter, cuts[parameter.name], hint, rootPath),
      for (final function in unsupplied)
        for (final parameter in function.parameters)
          // The declaring parameter `final int x` can be reported as a field.
          if (!reported.covers(function.owner.path, parameter.name.start))
            _finding(function, parameter, null, unsuppliedHint, rootPath),
    ];
  }

  /// The parameters of [owner] that its body never reads, and the optional
  /// ones that it uses, or `null` when it has no body that could use them.
  /// `this.x` counts as used, because it sets a field. A parameter that a
  /// `// ciach:` marker keeps is left out.
  _ReportableParameters? _reportableParameters(Candidate owner) {
    final path = owner.path;
    final declared = _sources.parameterListOf(path, owner.outline);
    if (declared == null || !_sources.canReadParameters(path, owner.outline)) {
      return null;
    }
    final (:list, :parameters) = declared;
    final scope = _sources.parameterScopeOf(owner);
    final marked = _sources.parameterMarkers(path, owner.outline);
    bool isUnread(Parameter parameter) =>
        parameter.kind == .plain &&
        !_sources.isRead(path, scope, parameter.name);
    final unmarked = parameters
        .whereNot((parameter) => marked.containsKey(parameter.name))
        .toList();
    return (
      list: list,
      unread: unmarked
          .where((p) => isUnread(p) && !_isWildcard(p.name.text))
          .toList(),
      optional: [
        // The callers of a conditional import resolve to one of its variants,
        // so the others don't have all of their calls as references.
        if (!_conditionalImports.contains(path))
          for (final parameter in unmarked)
            if (parameter.isOptional &&
                parameter.kind != .superParameter &&
                !isUnread(parameter))
              parameter,
      ],
    );
  }

  /// Returns the finding for [parameter] of [function]. Without a [cut], it is
  /// report-only and shows [hint].
  UnusedDeclaration _finding(
    CalledFunction function,
    Parameter parameter,
    ParameterCut? cut,
    String hint,
    String rootPath,
  ) {
    final (:owner, :list, parameters: _, calls: _) = function;
    final ownerName = owner.symbol.declarationName(owner.container);
    final start = parameter.name.start;
    return .new(
      name: parameter.name.text,
      kind: parameterKind,
      filePath: relativePosix(owner.path, rootPath),
      line: start.line + 1,
      column: start.character + 1,
      isPrivate:
          isPrivateName(ownerName) ||
          (owner.container?.let(isPrivateName) ?? false),
      container: owner.parameterContainer,
      range: list.rangeOf(parameter.entry).toDeclarationRange,
      cut: cut?.cut,
      coupledRemovals: cut?.arguments ?? const [],
      removalBlocked: cut == null,
      hint: cut == null ? hint : null,
    );
  }

  /// Whether [name] is `_`, `__` or longer, which marks a parameter as unused
  /// on purpose.
  static bool _isWildcard(String name) => name.split('').every((c) => c == '_');
}
