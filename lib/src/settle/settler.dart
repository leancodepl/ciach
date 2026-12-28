import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/conditional_imports.dart';
import 'package:ciach/src/conventions/flutter_widgets.dart';
import 'package:ciach/src/conventions/freezed.dart';
import 'package:ciach/src/fetch/candidate_references.dart';
import 'package:ciach/src/fetch/cross_library_refs.dart';
import 'package:ciach/src/fetch/dynamic_uses.dart';
import 'package:ciach/src/fetch/enum_index_reads.dart';
import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/clause_only_types.dart';
import 'package:ciach/src/settle/dead_spans.dart';
import 'package:ciach/src/settle/emptied_containers.dart';
import 'package:ciach/src/settle/enum_index_shifts.dart';
import 'package:ciach/src/settle/inherited_uses.dart';
import 'package:ciach/src/settle/initializer_effects.dart';
import 'package:ciach/src/settle/late_references.dart';
import 'package:ciach/src/settle/needed_declarations.dart';
import 'package:ciach/src/settle/never_read_fields.dart';
import 'package:ciach/src/settle/overrides.dart';
import 'package:ciach/src/settle/probed_references.dart';
import 'package:ciach/src/settle/recovery.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/removable.dart';
import 'package:ciach/src/settle/remove_safety.dart';
import 'package:ciach/src/settle/settled.dart';
import 'package:ciach/src/settle/superclasses.dart';
import 'package:ciach/src/settle/test_only.dart';
import 'package:ciach/src/settle/transitive.dart';
import 'package:ciach/src/settle/variable_cuts.dart';
import 'package:ciach/src/settle/verdict.dart';
import 'package:ciach/src/settle/whole_types.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

final _log = Logger('ciach.finder');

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
    required LspClient client,
    required SourceIndex sources,
    required ReferenceClassifier classifier,
    required ReferenceFetch fetch,
    required ConditionalImports conditionalImports,
    required DynamicUses dynamicUses,
    required EnumIndexReads enumIndexReads,
    required SuperclassChecks superclasses,
    required FetchedCandidates fetched,
    required Set<String> scannedPaths,
    required String analysisRoot,
  }) : _client = client,
       _sources = sources,
       _classifier = classifier,
       _fetch = fetch,
       _conditionalImports = conditionalImports,
       _dynamicUses = dynamicUses,
       _enumIndexReads = enumIndexReads,
       _superclasses = superclasses,
       _fetched = fetched,
       _scannedPaths = scannedPaths,
       _analysisRoot = analysisRoot;

  final FinderOptions options;
  final LspClient _client;
  final SourceIndex _sources;
  final ReferenceClassifier _classifier;
  final ReferenceFetch _fetch;
  final ConditionalImports _conditionalImports;
  final DynamicUses _dynamicUses;
  final EnumIndexReads _enumIndexReads;
  final SuperclassChecks _superclasses;

  /// The candidates with the server's first references. The references of the
  /// probed candidates are the uses `probeMembers` found, to which a round adds
  /// their full references before calling one dead.
  final FetchedCandidates _fetched;

  final Set<String> _scannedPaths;
  final String _analysisRoot;

  String get _rootPath => options.rootPath;

  late final _verdict = Verdict(
    options: options,
    sources: _sources,
    classifier: _classifier,
  );

  late final _recovery = ReferenceRecovery(
    sources: _sources,
    classifier: _classifier,
    concurrency: options.concurrency,
  );

  late final _clauseOnly = ClauseOnlyTypes(
    sources: _sources,
    classifier: _classifier,
    verdict: _verdict,
  );

  late final _transitive = TransitiveSweep(
    classifier: _classifier,
    verdict: _verdict,
  );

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

  late final _overrides = OverrideRemovals(
    _client,
    _sources,
    scannedPaths: _scannedPaths,
    rootPath: _rootPath,
    skipOverrides: options.skipOverrides,
  );

  late final _late = LateReferences(
    candidates: _fetched.refsByCandidate.keys,
    classifier: _classifier,
    conditionalImports: _conditionalImports,
  );

  late final _probedRefs = ProbedReferences(
    fetch: _fetch,
    late: _late,
    probed: _fetched.probed,
  );

  late final _inheritedUses = InheritedUses(
    client: _client,
    fetch: _fetch,
    late: _late,
    classifier: _classifier,
    candidates: _fetched.refsByCandidate.keys,
    concurrency: options.concurrency,
  );

  late final _needed = NeededDeclarations(
    constructors: .new(
      signatures: .new(_client),
      sources: _sources,
      rootPath: _rootPath,
    ),
    clauseTypes: .new(
      client: _client,
      sources: _sources,
      classifier: _classifier,
      verdict: _verdict,
      hasUnknownReferences: _hasUnknownReferences,
      rootPath: _rootPath,
    ),
  );

  /// The candidates that an earlier round found removable, except the members
  /// of a type that was removable in the same round. A group guard (every value
  /// of an enum, every constructor of a class) doesn't block them later: the
  /// members that joined the group since stay blocked, so the group isn't
  /// emptied, and removing these alone was safe. Otherwise blocking one would
  /// revive what only it referenced, unblock it, and so on every other round.
  final _removableBefore = <Candidate>{};

  /// Only a guard: each round deletes more of a finite source than the last,
  /// so the rounds end on their own.
  static const _maxRounds = 16;

  /// Whether a lookup of the references of [candidate] failed, so that it
  /// counts as used.
  bool _hasUnknownReferences(Candidate candidate) =>
      _inheritedUses.keeps(candidate) ||
      _probedRefs.fullReferencesFailed(candidate);

  /// The findings for the candidates.
  Future<Settled> settle() async {
    var refs = _fetched.refsByCandidate;
    var crossLib = CrossLibraryReferences.empty;
    DeadSpans firstSpans() =>
        options.transitive ? _transitive.allUnreached(refs, _rootPath) : .empty;
    var deadSpans = firstSpans();
    if (await _inheritedUses.withUses(refs, deadSpans) case final withUses?) {
      refs = withUses;
      deadSpans = firstSpans();
    }
    if (options.transitive) {
      _log.info(
        'Round 1: checking the ${plural(deadSpans.length, 'declaration', 'declarations')} no live code reaches…',
      );
    }
    RoundVerdicts settled;
    for (var round = 1; ; round++) {
      final liveRefs = TransitiveSweep.liveRefs(refs, deadSpans);
      crossLib = crossLib.merged(
        await _recovery.recover(_client, liveRefs, refs),
      );
      settled = await _round(
        refs,
        liveRefs,
        crossLib.whereNot(deadSpans.covers),
        deadSpans,
      );
      final unused = settled.unused;
      DeadSpans sweep(
        Map<Candidate, List<Location>> refs,
        Map<Candidate, UnusedDeclaration> findings,
      ) => _transitive.sweep(refs, crossLib, findings, _rootPath);
      if (options.transitive) {
        final (refs: withLateRefs, spans: next) = await withLateReferences(
          refs,
          (refs) => sweep(refs, unused),
          _probedRefs,
          _inheritedUses,
        );
        refs = withLateRefs ?? refs;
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
        _logLastRound(round, isSettled: isSettled);
      }
      final rest = await _needed.keepIn(unused, refs, crossLib);
      if (rest == null) {
        break;
      }
      // What the kept declarations use is alive again, so the group guards
      // apply to it anew. The restarts end, because each keeps another one.
      _removableBefore.clear();
      deadSpans = options.transitive ? sweep(refs, rest) : .empty;
      round = 0;
    }
    ReferenceRecovery.logKept(settled.recovered);
    final testOnly = await _testOnly.findings(
      settled.used,
      refs,
      deadSpans,
      crossLib.whereNot(deadSpans.covers),
      _probedRefs,
      _rootPath,
    );
    return (
      unused: settled.unused.values.sorted(compareByLocation),
      docOnly: settled.docOnly.sorted(compareByLocation),
      testOnly: testOnly,
      neverRead: await _neverReadFields.among(
        _client,
        refs,
        reported: [...settled.unused.values, ...settled.docOnly, ...testOnly],
        deadSpans: deadSpans,
        probedRefs: _probedRefs,
        dynamicUses: _dynamicUses,
        rootPath: _rootPath,
      ),
      recovered: settled.recovered,
      emptied: emptiedContainers(settled.unused, _rootPath),
    );
  }

  static void _logLastRound(int round, {required bool isSettled}) {
    if (!isSettled) {
      _log.warning(
        'Stopping after $_maxRounds rounds; later rounds may find more.',
      );
    } else if (round > 1) {
      _log.fine('Settled after ${plural(round, 'round', 'rounds')}.');
    }
  }

  /// One round, classifying from [liveRefs]. [refsByCandidate] still holds the
  /// references into [deadSpans], for [DeadSpans.referrersAmong].
  Future<RoundVerdicts> _round(
    Map<Candidate, List<Location>> refsByCandidate,
    Map<Candidate, List<Location>> liveRefs,
    CrossLibraryReferences crossLib,
    DeadSpans deadSpans,
  ) async {
    final statuses = {
      for (final MapEntry(key: candidate, value: refs) in liveRefs.entries)
        candidate: _hasUnknownReferences(candidate)
            ? RefStatus.used
            : _classifier.classify(candidate, refs, crossLib),
    };

    final recovered = _recovery.warnings(
      liveRefs,
      crossLib,
      _rootPath,
      _analysisRoot,
    );

    // A deser-only union arm reads zero references but is a live serialization
    // member.
    final freezedUnionArms = deserializationOnlyArms(statuses, _sources);

    final safety = await RemoveSafety.analyze(
      _sources,
      statuses,
      liveRefs,
      _superclasses.needsConstructorArguments,
    );

    // `--remove` keeps a type that only doc comments mention, or whose
    // references the server failed to find, and its members.
    final keptTypes = [
      ..._fetch.uncheckedTypes,
      for (final MapEntry(key: candidate, value: status) in statuses.entries)
        if (status == .docOnly && candidate.isType) candidate,
    ];

    bool isSuppressed(Candidate candidate) =>
        _verdict.isSuppressed(candidate, freezedUnionArms, safety);

    List<Candidate> unsuppressed(RefStatus wanted) => [
      for (final MapEntry(key: candidate, value: status) in statuses.entries)
        if (status == wanted && !isSuppressed(candidate)) candidate,
    ];

    final reported = unsuppressed(.unused).toSet();

    final reportOnlyTypes = _wholeTypes.reportOnly(
      statuses,
      reported,
      _removableBefore,
      safety,
    );

    // Every locale overrides each translation, which makes its overrides slow
    // to find. They matter only when one of them also overrides another
    // reported member, which then has the same name.
    final otherNames = {
      for (final candidate in reported)
        if (!_verdict.isTranslation(candidate)) candidate.symbol.name,
    };
    bool mayShareOverrides(Candidate candidate) =>
        !_verdict.isTranslation(candidate) ||
        otherNames.contains(candidate.symbol.name);

    // Remove a dead member's overrides with it. If an override has to stay,
    // for example because it is in a doc-only type, keep the member too.
    final overridden = await _overrides.couple(
      reported
          .where(_verdict.canBeOverridden)
          .where(mayShareOverrides)
          .toList(),
      kept: .of([
        for (final type in keptTypes) _verdict.finding(type),
      ], _rootPath),
      concurrency: options.concurrency,
    );

    final unused = {
      for (final candidate in reported)
        candidate: _unusedFinding(
          candidate,
          refsByCandidate: refsByCandidate,
          liveRefs: liveRefs,
          overridden: overridden[candidate],
          safety: safety,
          neededHint: _needed.constructors.hintFor(candidate),
          deadSpans: deadSpans,
        ),
    };
    // An extension with a used member is used. A doc-only type is reported
    // once, without its members, by [WholeTypes.report].
    final docOnly = [
      for (final MapEntry(key: candidate, value: status) in statuses.entries)
        if (status == .docOnly &&
            !safety.isUsedExtension(candidate) &&
            !reportOnlyTypes.containsKey(candidate.key) &&
            !reportOnlyTypes.containsKey(candidate.containerKey))
          _verdict.finding(candidate),
    ];
    // Make the findings `--remove` can't delete report-only now, so that the
    // next `--transitive` round keeps alive what they reference, and a class
    // that keeps one isn't listed as left empty.
    final withIndexesKept = await withReadIndexesKept(
      unused,
      statuses.keys,
      _conditionalImports,
      _enumIndexReads,
    );
    final withKept = await _overrides.withOverridesKept(
      withEffectsKept(_sources, withIndexesKept, _rootPath),
    );
    final cut = withVariableCuts(_sources, withKept, _rootPath);
    // Members of a type reported once as report-only aren't reported, so
    // `--remove` must not count them as removed.
    final removable = removableIn(cut)
      ..removeWhere(
        (candidate) => reportOnlyTypes.containsKey(candidate.containerKey),
      );
    _removableBefore.addAll(removableWhileTypeStays(removable));
    final clauseOnly = _clauseOnly.findings(
      statuses,
      refsByCandidate,
      liveRefs,
      removable,
      deadSpans,
      _scannedPaths,
      _rootPath,
      isNeeded: _needed.clauseTypes.keeps,
    );
    final withWholeTypes = _wholeTypes.report(
      {...cut, ...clauseOnly},
      reportOnlyTypes,
      _removableBefore,
    );

    return (
      unused: deadSpans.withoutEnclosed(withWholeTypes, _rootPath),
      docOnly: docOnly,
      recovered: recovered,
      used: unsuppressed(.used),
    );
  }

  UnusedDeclaration _unusedFinding(
    Candidate candidate, {
    required Map<Candidate, List<Location>> refsByCandidate,
    required Map<Candidate, List<Location>> liveRefs,
    required OverriddenMember? overridden,
    required RemoveSafety safety,
    required String? neededHint,
    required DeadSpans deadSpans,
  }) {
    final blockedByOverride = overridden?.blocked ?? false;
    final pairedState = candidate.symbol.kind == .class$
        ? _sources.pairedStateRemovals(candidate, liveRefs, _rootPath)
        : null;
    final blockedByState = pairedState?.blocked ?? false;
    return _verdict.finding(
      candidate,
      coupledRemovals:
          pairedState?.removals ?? overridden?.removals ?? const [],
      removalBlocked:
          _verdict.isRemovalBlocked(
            candidate,
            liveRefs[candidate]!,
            safety,
            groupGuards: !_removableBefore.contains(candidate),
          ) ||
          neededHint != null ||
          blockedByOverride ||
          blockedByState,
      hint:
          neededHint ??
          _verdict.hintFor(candidate) ??
          (blockedByOverride ? Verdict.overriddenHint : null) ??
          (blockedByState ? Verdict.pairedStateHint : null),
      onlyReferencedFrom: deadSpans.referrersAmong(
        _classifier.externalRefs(candidate, refsByCandidate[candidate]!),
      ),
    );
  }
}
