import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/conventions/flutter_widgets.dart';
import 'package:ciach/src/conventions/freezed.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/clause_only_types.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/emptied_containers.dart';
import 'package:ciach/src/settle/enum_index_shifts.dart';
import 'package:ciach/src/settle/inherited_uses.dart';
import 'package:ciach/src/settle/late_references.dart';
import 'package:ciach/src/settle/needed_constructors.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/overrides.dart';
import 'package:ciach/src/settle/probed_references.dart';
import 'package:ciach/src/settle/recovery.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/remove_safety.dart';
import 'package:ciach/src/settle/superclasses.dart';
import 'package:ciach/src/settle/test_only.dart';
import 'package:ciach/src/settle/transitive.dart';
import 'package:ciach/src/settle/variable_cuts.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/settle/whole_types.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

/// What a run reports, sorted by location.
typedef Settled = ({
  List<UnusedDeclaration> unused,
  List<UnusedDeclaration> docOnly,
  List<UnusedDeclaration> testOnly,
  List<NeverReadField> neverRead,
  List<RecoveredReference> recovered,
  List<EmptiedContainer> emptied,
});

/// What one round settles.
typedef _Verdicts = ({
  List<UnusedDeclaration> unused,
  List<UnusedDeclaration> docOnly,
  List<RecoveredReference> recovered,

  /// The used candidates, by index, that are not suppressed.
  List<int> used,
});

/// From references to findings: settles each candidate's verdict — classifies
/// it, applies the conventions and remove-safety, couples overrides — and
/// builds the sorted report. With `transitive`, every candidate starts dead
/// and only what live code reaches is revived (see [TransitiveSweep]), so dead
/// cycles are reported too. Each round then settles the verdicts, and what a
/// round keeps revives what it reaches, until the dead set stops changing.
/// Rounds reuse the fetched references and cached override lookups, and probe
/// only the names a round newly leaves unreferenced.
final class Settler {
  Settler({
    required this.options,
    required SourceIndex sources,
    required FreezedUnions freezed,
    required ReferenceClassifier classifier,
    required Verdict verdict,
    required ReferenceFetch fetch,
    required ConditionalImports conditionalImports,
  }) : _sources = sources,
       _freezed = freezed,
       _classifier = classifier,
       _verdict = verdict,
       _fetch = fetch,
       _conditionalImports = conditionalImports;

  final FinderOptions options;
  final SourceIndex _sources;
  final FreezedUnions _freezed;
  final ReferenceClassifier _classifier;
  final Verdict _verdict;
  final ReferenceFetch _fetch;
  final ConditionalImports _conditionalImports;

  late final _recovery = ReferenceRecovery(
    sources: _sources,
    classifier: _classifier,
    concurrency: options.concurrency,
  );

  late final _clauseOnly = ClauseOnlyTypes(
    sources: _sources,
    classifier: _classifier,
    verdict: _verdict,
    fetch: _fetch,
  );

  late final _transitive = TransitiveSweep(
    classifier: _classifier,
    verdict: _verdict,
  );

  late final _variableCuts = VariableCuts(fetch: _fetch, sources: _sources);

  late final _wholeTypes = WholeTypes(verdict: _verdict);

  late final _testOnly = TestOnlyDeclarations(
    classifier: _classifier,
    verdict: _verdict,
    transitive: options.transitive,
  );

  late final _neverReadFields = NeverReadFields(
    sources: _sources,
    fetch: _fetch,
    verdict: _verdict,
    conditionalImports: _conditionalImports,
    concurrency: options.concurrency,
  );

  /// The candidates that an earlier round found removable, except the members
  /// of a type that was removable in the same round. A group guard (every value
  /// of an enum, every constructor of a class) doesn't block them later: the
  /// members that joined the group since stay blocked, so the group isn't
  /// emptied, and removing these alone was safe. Otherwise blocking one would
  /// revive what only it referenced, unblock it, and so on every other round.
  final _removableBefore = <int>{};

  /// Only a guard: each round deletes more of a finite source than the last,
  /// so the rounds end on their own.
  static const _maxRounds = 16;

  /// The findings for [candidates], from the server's [refsByCandidate].
  /// The references of the [probed] candidates are the uses `probeMembers`
  /// found, to which a round adds their full references before calling one
  /// dead.
  Future<Settled> settle(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate, {
    required Set<String> scannedPaths,
    required String rootPath,
    required String analysisRoot,
    required DynamicUses dynamicUses,
    required SuperclassChecks superclasses,
    Set<Candidate> probed = const {},
  }) async {
    final neededConstructors = NeededConstructors(
      signatures: .new(client),
      sources: _sources,
      rootPath: rootPath,
    );
    final overrides = OverrideRemovals(
      client,
      _sources,
      scannedPaths: scannedPaths,
      rootPath: rootPath,
    );

    final late = LateReferences(
      candidates: candidates,
      classifier: _classifier,
      conditionalImports: _conditionalImports,
    );
    final probedRefs = ProbedReferences(
      fetch: _fetch,
      late: late,
      client: client,
      candidates: candidates,
      rootPath: rootPath,
      probed: probed,
    );
    final inheritedUses = InheritedUses(
      client: client,
      fetch: _fetch,
      late: late,
      classifier: _classifier,
      candidates: candidates,
      concurrency: options.concurrency,
    );
    final enumIndexReads = EnumIndexReads(
      client: client,
      sources: _sources,
      analyzedFiles: dartFilesUnder(
        rootPath: rootPath,
        analysisRoot: analysisRoot,
      ),
      dynamicUses: dynamicUses,
      concurrency: options.concurrency,
    );
    var refs = refsByCandidate;

    var crossLib = CrossLibraryReferences.empty;
    DeadSpans firstSpans() => options.transitive
        ? _transitive.allUnreached(candidates, refs, rootPath)
        : .empty;
    refs = await inheritedUses.withUses(refs, firstSpans()) ?? refs;
    var deadSpans = firstSpans();
    if (options.transitive) {
      _log.info(
        'Round 1: checking the ${plural(deadSpans.length, 'declaration', 'declarations')} no live code reaches…',
      );
    }
    _Verdicts settled;
    Map<UnusedDeclaration, int> candidateOf;
    for (var round = 1; ; round++) {
      final liveRefs = TransitiveSweep.liveRefs(refs, deadSpans);
      crossLib = crossLib.merged(
        await _recovery.recover(client, candidates, liveRefs, refs),
      );
      final result = await _round(
        client,
        candidates,
        refs,
        liveRefs,
        crossLib.whereNot(deadSpans.covers),
        deadSpans,
        superclasses,
        neededConstructors,
        overrides,
        inheritedUses,
        probedRefs,
        enumIndexReads,
        scannedPaths,
        rootPath,
        analysisRoot,
      );
      settled = result.settled;
      candidateOf = result.candidateOf;
      DeadSpans sweep(
        List<List<Location>> refs,
        Map<UnusedDeclaration, int> candidateOf,
      ) => _transitive.sweep(candidates, refs, crossLib, candidateOf, rootPath);
      if (options.transitive) {
        final withLateRefs = await withLateReferences(
          refs,
          (refs) => sweep(refs, result.candidateOf),
          probedRefs,
          inheritedUses,
        );
        refs = withLateRefs ?? refs;
        final next = sweep(refs, result.candidateOf);
        // When a lookup adds references to a member or keeps it, this round
        // reported it without them, so the next round has to run even if the
        // spans stay the same.
        final isSettled = next.sameAs(deadSpans) && withLateRefs == null;
        if (!isSettled && round < _maxRounds) {
          _log.info(
            'Round ${round + 1}: checking what only the '
            '${plural(next.length, 'removable finding', 'removable findings')} referenced…',
          );
          deadSpans = next;
          continue;
        }
        if (!isSettled) {
          _log.warning(
            'Stopping after $_maxRounds rounds; later rounds may find more.',
          );
        } else if (round > 1) {
          _log.fine('Settled after ${plural(round, 'round', 'rounds')}.');
        }
      }
      final restart = await _spansWithKept(
        neededConstructors,
        candidates,
        candidateOf,
        (rest) => sweep(refs, rest),
      );
      if (restart == null) {
        break;
      }
      deadSpans = restart;
      round = 0;
    }
    ReferenceRecovery.logKept(settled.recovered);
    final testOnly = await _testOnly.findings(
      candidates,
      settled.used,
      refs,
      deadSpans,
      crossLib.whereNot(deadSpans.covers),
      probedRefs,
      rootPath,
    );
    return (
      unused: settled.unused.sorted(compareByLocation),
      docOnly: settled.docOnly.sorted(compareByLocation),
      testOnly: testOnly,
      neverRead: await _neverReadFields.among(
        client,
        candidates,
        refs,
        reported: [...settled.unused, ...settled.docOnly, ...testOnly],
        deadSpans: deadSpans,
        probedRefs: probedRefs,
        dynamicUses: dynamicUses,
        rootPath: rootPath,
      ),
      recovered: settled.recovered,
      emptied: emptiedContainers(candidates, candidateOf, rootPath),
    );
  }

  /// Keeps the constructors that a field needs, now that it is known which
  /// fields stay, and returns the dead spans to start the rounds over with, or
  /// `null` when every such constructor is kept already.
  Future<DeadSpans?> _spansWithKept(
    NeededConstructors neededConstructors,
    List<Candidate> candidates,
    Map<UnusedDeclaration, int> candidateOf,
    DeadSpans Function(Map<UnusedDeclaration, int> candidateOf) sweep,
  ) async {
    final rest = await neededConstructors.keepIn(candidates, candidateOf);
    if (rest == null) {
      return null;
    }
    // What the kept constructors use is alive again, so the group guards apply
    // to it anew. The restarts end, because each keeps another constructor.
    _removableBefore.clear();
    return options.transitive ? sweep(rest) : .empty;
  }

  /// One round, classifying from [liveRefs], with each unused finding's
  /// candidate index. [refsByCandidate] still holds the references into
  /// [deadSpans], for [DeadSpans.referrersAmong].
  Future<({_Verdicts settled, Map<UnusedDeclaration, int> candidateOf})> _round(
    LspClient client,
    List<Candidate> candidates,
    List<List<Location>> refsByCandidate,
    List<List<Location>> liveRefs,
    CrossLibraryReferences crossLib,
    DeadSpans deadSpans,
    SuperclassChecks superclasses,
    NeededConstructors neededConstructors,
    OverrideRemovals overrides,
    InheritedUses inheritedUses,
    ProbedReferences probedRefs,
    EnumIndexReads enumIndexReads,
    Set<String> scannedPaths,
    String rootPath,
    String analysisRoot,
  ) async {
    final statuses = [
      for (final (i, candidate) in candidates.indexed)
        if (inheritedUses.keeps(candidate) ||
            probedRefs.fullReferencesFailed(candidate))
          RefStatus.used
        else
          _classifier.classify(candidate, liveRefs[i], crossLib),
    ];

    final recovered = _recovery.warnings(
      candidates,
      liveRefs,
      crossLib,
      rootPath,
      analysisRoot,
    );

    // A deser-only union arm reads zero references but is a live serialization
    // member.
    final freezedUnionArms = _freezed.deserializationOnlyArms(
      candidates,
      statuses,
      _sources,
    );

    final deadClassNames = Verdict.deadClassNames(candidates, statuses);

    final safety = await RemoveSafety.analyze(
      _sources,
      candidates,
      statuses,
      liveRefs,
      deadClassNames,
      superclasses.needsConstructorArguments,
    );

    // `--remove` keeps a type that only doc comments mention, or whose
    // references the server failed to find, and its members.
    final keptTypes = [
      ..._fetch.uncheckedTypes,
      for (final (i, candidate) in candidates.indexed)
        if (statuses[i] == .docOnly && candidate.isType) candidate,
    ];

    bool isSuppressed(int i) => _verdict.isSuppressed(
      candidates[i],
      i,
      freezedUnionArms,
      deadClassNames,
      safety,
    );

    Iterable<int> unsuppressed(RefStatus wanted) => [
      for (final (i, status) in statuses.indexed)
        if (status == wanted && !isSuppressed(i)) i,
    ];

    final reported = unsuppressed(.unused).toSet();

    final reportOnlyTypes = _wholeTypes.reportOnly(
      candidates,
      statuses,
      reported,
      _removableBefore,
      safety,
    );

    // Remove a dead member's overrides with it. If an override has to stay,
    // for example because it is in a doc-only type, keep the member too.
    final overridden = await overrides.couple(
      candidates,
      reported
          .where((index) => _verdict.canBeOverridden(candidates[index]))
          .toList(),
      kept: .of([
        for (final type in keptTypes) _verdict.finding(type, rootPath),
      ], rootPath),
      concurrency: options.concurrency,
    );

    final unusedEnums = {
      for (final (i, candidate) in candidates.indexed)
        if (statuses[i] == .unused && candidate.symbol.kind == .enum$)
          if (!candidate.isEnumValue) candidate.key,
    };
    final blockedByIndex = await valuesWithReadIndexAfter(
      reported
          .map((i) => candidates[i])
          .whereNot((value) => unusedEnums.contains(value.containerKey)),
      enumIndexReads,
    );

    final unused = <UnusedDeclaration>[];
    final candidateOf = <UnusedDeclaration, int>{};
    final docOnly = <UnusedDeclaration>[];
    for (final (i, candidate) in candidates.indexed) {
      switch (statuses[i]) {
        case .unused when reported.contains(i):
          final finding = _unusedFinding(
            i,
            candidates: candidates,
            refsByCandidate: refsByCandidate,
            liveRefs: liveRefs,
            overridden: overridden[i],
            safety: safety,
            neededHint: neededConstructors.hintFor(candidate),
            blockedByIndex: blockedByIndex.contains(candidate),
            deadSpans: deadSpans,
            rootPath: rootPath,
          );
          unused.add(finding);
          candidateOf[finding] = i;
        // An extension with a used member is used. A doc-only type is reported
        // once, without its members, by [WholeTypes.report].
        case .docOnly
            when safety.isUsedExtension(candidate) ||
                reportOnlyTypes.containsKey(candidate.key) ||
                reportOnlyTypes.containsKey(candidate.containerKey):
          break;
        case .docOnly:
          docOnly.add(_verdict.finding(candidate, rootPath));
        case .unused || .used:
          break;
      }
    }
    // Make the fields and variables `--remove` can't cut out report-only now,
    // so that the next `--transitive` round keeps alive what they reference,
    // and a class that keeps one isn't listed as left empty.
    final cut = await _variableCuts.withCuts(client, unused, rootPath);
    final cutCandidateOf = {
      for (final (k, finding) in cut.indexed) finding: candidateOf[unused[k]]!,
    };
    // Members of a type reported once as report-only aren't reported, so
    // `--remove` must not count them as removed.
    final removable = removableIndices(cutCandidateOf)
      ..removeWhere(
        (i) => reportOnlyTypes.containsKey(candidates[i].containerKey),
      );
    _removableBefore.addAll(removableWhileTypeStays(candidates, removable));
    for (final (:candidate, :finding) in await _clauseOnly.findings(
      client,
      candidates,
      statuses,
      refsByCandidate,
      liveRefs,
      removable,
      deadSpans,
      scannedPaths,
      rootPath,
    )) {
      cut.add(finding);
      cutCandidateOf[finding] = candidate;
    }
    _wholeTypes.report(
      cut,
      candidates,
      cutCandidateOf,
      reportOnlyTypes,
      _removableBefore,
      rootPath,
    );

    DeadSpans.dropEnclosedInDead(cut, deadSpans, rootPath);

    return (
      settled: (
        unused: cut,
        docOnly: docOnly,
        recovered: recovered,
        used: unsuppressed(.used).toList(),
      ),
      candidateOf: {
        for (final finding in cut) finding: cutCandidateOf[finding]!,
      },
    );
  }

  UnusedDeclaration _unusedFinding(
    int i, {
    required List<Candidate> candidates,
    required List<List<Location>> refsByCandidate,
    required List<List<Location>> liveRefs,
    required OverriddenMember? overridden,
    required RemoveSafety safety,
    required String? neededHint,
    required bool blockedByIndex,
    required DeadSpans deadSpans,
    required String rootPath,
  }) {
    final candidate = candidates[i];
    final refs = liveRefs[i];
    final blockedByOverride = overridden?.blocked ?? false;
    final pairedState = candidate.symbol.kind == .class$
        ? _sources.pairedStateRemovals(
            candidate,
            refs,
            candidates,
            liveRefs,
            rootPath,
          )
        : null;
    final blockedByState = pairedState?.blocked ?? false;
    return _verdict.finding(
      candidate,
      rootPath,
      coupledRemovals:
          pairedState?.removals ?? overridden?.removals ?? const [],
      removalBlocked:
          _verdict.isRemovalBlocked(
            candidate,
            refs,
            safety,
            groupGuards: !_removableBefore.contains(i),
          ) ||
          neededHint != null ||
          blockedByIndex ||
          blockedByOverride ||
          blockedByState,
      hint:
          neededHint ??
          _verdict.hintFor(candidate) ??
          (blockedByIndex ? Verdict.enumIndexHint : null) ??
          (blockedByOverride ? Verdict.overriddenHint : null) ??
          (blockedByState ? Verdict.pairedStateHint : null),
      onlyReferencedFrom: deadSpans.referrersAmong(
        _classifier.externalRefs(candidate, refsByCandidate[i]),
      ),
    );
  }
}
