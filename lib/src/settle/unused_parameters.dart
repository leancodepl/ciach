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
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/function_calls.dart';
import 'package:ciach/src/settle/parameter_removal.dart';
import 'package:ciach/src/settle/unsupplied_parameters.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;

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
       _removal = .new(sources: sources, fetch: fetch);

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
  /// out, and so is a `this.x` among [neverReadFieldSetters], because the
  /// finding for its field covers it.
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
    required Set<Location> neverReadFieldSetters,
  }) async {
    final reported = DeadSpans.of(findings, rootPath, withReportOnly: true);
    final live = owners
        .whereNot(
          (owner) =>
              reported.covers(owner.path, owner.symbol.selectionRange.start),
        )
        .toList();
    await _fetchSyntax(client, live);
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
    final settersOfNeverRead = {
      for (final setter in neverReadFieldSetters)
        (SourceIndex.pathOf(setter.uri), setter.range.start),
    };
    final unread = [
      for (final (i, (:owner, :parameters)) in reportable.indexed)
        if (calls[i] case final calls? when parameters.unread.isNotEmpty)
          (owner: owner, parameters: parameters.unread, calls: calls),
    ];
    final optional = [
      for (final (i, (:owner, :parameters)) in reportable.indexed)
        if (calls[i] case final calls? when parameters.optional.isNotEmpty)
          (owner: owner, parameters: parameters.optional, calls: calls),
    ];
    await _removal.fetchSyntax(client, unread);
    final unsupplied = await UnsuppliedParameters(
      client: client,
      sources: _sources,
      fetch: _fetch,
      conditionalImports: _conditionalImports,
      dynamicUses: dynamicUses,
      concurrency: _concurrency,
    ).among(optional);
    return [
      for (final function in unread)
        for (final MapEntry(key: parameter, value: cut) in _withCuts(
          function,
          rootPath,
          scannedPaths,
        ).entries)
          _finding(function.owner, parameter, cut, hint, rootPath),
      for (final (i, function) in optional.indexed)
        for (final parameter in unsupplied[i])
          // The declaring parameter `final int x` can be reported as a field.
          if (!reported.covers(function.owner.path, parameter.name.start) &&
              !settersOfNeverRead.contains((
                function.owner.path,
                parameter.name.start,
              )))
            _finding(
              function.owner,
              parameter.name,
              null,
              unsuppliedHint,
              rootPath,
            ),
    ];
  }

  /// Fetches the syntax nodes that [_reportableParameters] needs for [owners].
  Future<void> _fetchSyntax(LspClient client, List<Candidate> owners) async {
    await _fetch.fetchSelectionRangesAt(client, [
      for (final owner in owners)
        for (final position in [
          owner.symbol.selectionRange.start,
          ?_sources.redirectProbePosition(owner),
          for (final parameter in _sources.parameterDeclarations(
            owner.path,
            owner.outline,
          ))
            parameter.start,
        ])
          (path: owner.path, position: position),
    ]);
    await _fetch.fetchSelectionRangesAt(client, [
      for (final owner in owners)
        if (_sources.optionalParameterListOf(owner.path, owner.outline)
            case final list?)
          ..._sources.tokenStartsIn(owner.path, list),
    ]);
  }

  /// [function]'s parameters, each with the text that `--remove` deletes, or
  /// `null` for a parameter that it leaves in place.
  Map<SemanticToken, ParameterCut?> _withCuts(
    UnreadParameters function,
    String rootPath,
    Set<String> scannedPaths,
  ) {
    final cuts = _removal.cutsOf(function, rootPath, scannedPaths);
    return {
      for (final parameter in function.parameters) parameter: cuts[parameter],
    };
  }

  /// The parameters of [owner] that its body never reads, and the optional
  /// ones that it uses, or `null` when it has no body that could use them.
  /// `this.x` counts as used, because it sets a field.
  ({List<SemanticToken> unread, List<OptionalParameter> optional})?
  _reportableParameters(Candidate owner) {
    final path = owner.path;
    final outline = owner.outline;
    final optionalList = _sources.optionalParameterListOf(path, outline);
    final own = _sources.ownParameters(path, outline);
    final list =
        optionalList ??
        own.firstOrNull?.let(
          (first) => _sources.parameterListOf(path, outline, first),
        );
    if (list == null) {
      return null;
    }
    final isConstructor = owner.symbol.kind == .constructor;
    // A constructor's initializers can read its parameters, so a constructor
    // with no body still counts, unless it is `external`.
    if (isConstructor
        ? _sources.isRedirectingFactory(owner) ||
              _sources.isExternal(path, outline, list)
        : !_sources.hasBody(path, outline, list)) {
      return null;
    }
    // A primary constructor's parameters are also read in the class body: in
    // field initializers, and in its own `this` body.
    final scope = isConstructor && _sources.isDeclaredInTypeHeader(owner)
        ? owner.containerOutline?.codeRange
        : outline.codeRange;
    final unread = own
        .whereNot(
          (parameter) =>
              _sources.isRead(path, scope ?? outline.codeRange, parameter),
        )
        .toSet();
    return (
      unread: unread.whereNot((p) => _isWildcard(p.text)).toList(),
      optional: [
        if (optionalList != null)
          for (final parameter in _sources.optionalParameters(
            path,
            outline,
            optionalList,
          ))
            if (!unread.contains(parameter.name)) parameter,
      ],
    );
  }

  /// Returns the finding for [parameter] of [owner]. Without a [cut], it is
  /// report-only and shows [hint].
  UnusedDeclaration _finding(
    Candidate owner,
    SemanticToken parameter,
    ParameterCut? cut,
    String hint,
    String rootPath,
  ) {
    final ownerName = owner.symbol.declarationName(owner.container);
    final start = parameter.start;
    final range =
        _sources.selectionRangeAt(owner.path, start)?.range ??
        Range(
          start: start,
          end: .new(line: start.line, character: parameter.end),
        );
    return .new(
      name: parameter.text,
      kind: parameterKind,
      filePath: relativePosix(owner.path, rootPath),
      line: start.line + 1,
      column: start.character + 1,
      isPrivate:
          isPrivateName(ownerName) ||
          (owner.container?.let(isPrivateName) ?? false),
      container: owner.container?.let((c) => '$c.$ownerName') ?? ownerName,
      range: range.toDeclarationRange,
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
