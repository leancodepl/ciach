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
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/lsp/problems.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/parameter_removal.dart';
import 'package:ciach/src/source/parameters.dart';
import 'package:ciach/src/source/reference_kinds.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/concurrency.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Range;

const _unreportedParameters =
    'Could not check how a function is used; its parameters are not reported.';

/// Reports the parameters that the body of a function, method or constructor
/// never reads, when nothing else fixes its signature: it isn't an override,
/// nothing overrides it, and no code tears it off.
final class UnusedParameters {
  UnusedParameters({
    required SourceIndex sources,
    required ReferenceFetch fetch,
    required int concurrency,
  }) : _sources = sources,
       _fetch = fetch,
       _concurrency = concurrency,
       _removal = .new(sources: sources, fetch: fetch);

  static const hint = 'also remove its argument at every call';

  final SourceIndex _sources;
  final ReferenceFetch _fetch;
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

  /// Returns a finding for each parameter of [owners] that is never read. An
  /// owner that one of [findings] reports, alone or as part of an enclosing
  /// declaration, is left out. `--remove` deletes the parameters that
  /// [ParameterRemoval] accepts, given the files in [scannedPaths]; the
  /// others are report-only.
  Future<List<UnusedDeclaration>> findings(
    LspClient client,
    List<Candidate> owners,
    List<UnusedDeclaration> findings,
    String rootPath, {
    required Set<String> scannedPaths,
  }) async {
    final reported = DeadSpans.of(findings, rootPath, withReportOnly: true);
    final live = owners
        .whereNot(
          (owner) =>
              reported.covers(owner.path, owner.symbol.selectionRange.start),
        )
        .toList();
    await _fetch.fetchSelectionRanges(client, {
      for (final MapEntry(key: path, value: inFile)
          in live.groupListsBy((owner) => owner.path).entries)
        path: {
          for (final owner in inFile) ...[
            owner.symbol.selectionRange.start,
            ?_sources.redirectProbePosition(owner),
            for (final parameter in _sources.parameterDeclarations(
              path,
              owner.outline,
            ))
              parameter.start,
          ],
        },
    });
    final unread = [
      for (final owner in live)
        if (_unreadParameters(owner) case final parameters
            when parameters.isNotEmpty)
          (owner: owner, parameters: parameters),
    ];
    final calls = await mapPooled(
      unread,
      _concurrency,
      (entry) => _callsOf(client, entry.owner),
    );
    final functions = [
      for (final (i, (:owner, :parameters)) in unread.indexed)
        if (calls[i] case final calls?)
          (owner: owner, parameters: parameters, calls: calls),
    ];
    await _removal.fetchSyntax(client, functions);
    return [
      for (final function in functions)
        for (final MapEntry(key: parameter, value: cut) in _withCuts(
          function,
          rootPath,
          scannedPaths,
        ).entries)
          _finding(function.owner, parameter, cut, rootPath),
    ];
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

  /// The own parameters of [owner] that its body never reads, or none when it
  /// has no body that could read them.
  List<SemanticToken> _unreadParameters(Candidate owner) {
    final path = owner.path;
    final outline = owner.outline;
    final own = _sources.ownParameters(path, outline);
    final list = own.firstOrNull?.let(
      (first) => _sources.parameterListOf(path, outline, first),
    );
    if (list == null) {
      return const [];
    }
    final isConstructor = owner.symbol.kind == .constructor;
    // A constructor's initializers can read its parameters, so a constructor
    // with no body still counts, unless it is `external`.
    if (isConstructor
        ? _sources.isRedirectingFactory(owner) ||
              _sources.isExternal(path, outline, list)
        : !_sources.hasBody(path, outline, list)) {
      return const [];
    }
    // A primary constructor's parameters are also read in the class body: in
    // field initializers, and in its own `this` body.
    final scope = isConstructor && _sources.isDeclaredInTypeHeader(owner)
        ? owner.containerOutline?.codeRange
        : outline.codeRange;
    return [
      for (final parameter in own)
        if (!_isWildcard(parameter.text) &&
            !_sources.isRead(path, scope ?? outline.codeRange, parameter))
          parameter,
    ];
  }

  /// Returns the calls of [owner], or `null` when something other than its
  /// calls fixes its signature: a member that it overrides or that overrides
  /// it, a mixin application class that copies its constructor, or a
  /// reference that tears it off. `null` also when the server can't tell.
  Future<List<Location>?> _callsOf(LspClient client, Candidate owner) async {
    final name = owner.symbol.selectionRange.start;
    try {
      if (switch (owner.symbol.kind) {
        // The `@override` check in [reportsParametersOf] misses an override
        // that has no annotation.
        .method =>
          (await client.implementations(owner.uri, name)).isNotEmpty ||
              await client.superOf(owner.uri, name) != null,
        .constructor => await _isMixinApplicationSuperclass(client, owner),
        _ => false,
      }) {
        return null;
      }
      final refs = await client.references(owner.uri, name);
      await _fetch.fetchSelectionRanges(client, {
        for (final MapEntry(key: path, value: inFile)
            in refs.groupListsBy((ref) => SourceIndex.pathOf(ref.uri)).entries)
          path: {for (final ref in inFile) ref.range.start},
      });
      return refs.any(_tearsOff)
          ? null
          : refs.whereNot(_sources.isDocReference).toList();
    } on LspRequestException catch (e) {
      recordProblem(
        _unreportedParameters,
        e,
        path: owner.path,
        position: name,
        name: owner.symbol.declarationName(owner.container),
      );
      return null;
    }
  }

  /// Whether the class of the constructor [owner] is the superclass of a
  /// mixin application class, as `A` is in `class B = A with M;`. `B` gets a
  /// constructor with the same parameters for each constructor of `A`, and
  /// calls of it pass their arguments on.
  Future<bool> _isMixinApplicationSuperclass(
    LspClient client,
    Candidate owner,
  ) async {
    final name = owner.containerOutline?.element.range?.start;
    if (name == null) {
      return false;
    }
    for (final ref in await client.references(owner.uri, name)) {
      final unit = await client.outline(.parse(ref.uri));
      if (unit.childAt(ref.range.start)?.element.kind == .classTypeAlias) {
        return true;
      }
    }
    return false;
  }

  /// Whether [ref] uses the function it names other than by calling it. A
  /// doc comment link uses nothing.
  bool _tearsOff(Location ref) =>
      !_sources.isDocReference(ref) && !_sources.isCall(ref);

  /// Returns the finding for [parameter] of [owner]. Without a [cut], it is
  /// report-only.
  UnusedDeclaration _finding(
    Candidate owner,
    SemanticToken parameter,
    ParameterCut? cut,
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
