import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/conventions/serialization.dart';
import 'package:ciach/src/model/finder_options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/settle/reference_classifier.dart';
import 'package:ciach/src/settle/remove_safety.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/source/syntax_rules.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location;

/// What becomes of one unused candidate: silently suppressed, reported but
/// report-only, or a finding — and how that finding is spelled.
final class Verdict {
  Verdict({
    required this.options,
    required SourceIndex sources,
    required ReferenceClassifier classifier,
  }) : _sources = sources,
       _classifier = classifier;

  final FinderOptions options;
  final SourceIndex _sources;
  final ReferenceClassifier _classifier;

  /// Advisory note attached to a sole, zero-parameter private constructor
  /// (`Foo._();`) — the classic prevent-instantiation marker. Such a
  /// constructor is still reported (and removable) like any other dead code,
  /// but the note points at the idiomatic alternative.
  static const _preventInstantiationHint =
      'looks like a prevent-instantiation constructor — for a '
      'non-instantiable static-only class, prefer `abstract final class`';

  static const _primaryConstructorHint =
      'primary constructor — declared in the class header, so it cannot be removed without removing the class';

  static const _declaringParameterHint =
      'declaring parameter of the primary constructor — removing it changes '
      'the constructor signature at every call site';

  static const pairedStateHint =
      'its State class is used elsewhere, so it would be left extending State of a removed widget';

  /// The hint for a used enum whose values are all unused.
  static const emptiedEnumHint =
      'none of its values are used, and an enum needs at least one value';

  /// The hint for an unused enum value before one that stays.
  static const enumIndexHint =
      'removing it changes the `index` of the values after it, which the code reads';

  static const namedOnlyInClausesHint =
      'only `with` or `implements` clauses use it; `--remove` also removes it from them';

  static const overriddenHint =
      'overridden by a declaration --remove will not delete — that override would be left overriding nothing';

  /// The hint for a field or top-level variable whose cut the finder couldn't
  /// work out.
  static const noCutHint =
      "the analysis server didn't say where its statement ends, so `--remove` leaves it; remove it manually";

  /// The hint for a field with an initializer that `--remove` can't delete
  /// safely, or for a member with an override that is such a field.
  static const sideEffectHint =
      '`--remove` would delete an initializer that may have a side effect, such as a call';

  /// The hint for a member that stays because of [sideEffectHint] on another
  /// member that overrides the same declaration, or that it overrides.
  static const keptOverrideHint =
      'it overrides a member that `--remove` keeps, or such a member overrides it';

  /// The hint for a type with unused members that only doc comments mention.
  static const docOnlyTypeHint =
      'only doc comments mention it; remove those mentions and `--remove` deletes it';

  /// Names of classes flagged unused, per file. A whole dead class is removed
  /// as one node, taking its own constructor(s) with it, so those constructors
  /// must not also be reported (or removed) on their own.
  static Map<String, Set<String>> deadClassNames(
    List<Candidate> candidates,
    List<RefStatus> statuses,
  ) {
    final deadClassNames = <String, Set<String>>{};
    for (final (i, candidate) in candidates.indexed) {
      if (statuses[i] == .unused && candidate.symbol.kind == .class$) {
        deadClassNames
            .putIfAbsent(candidate.path, () => <String>{})
            .add(candidate.symbol.name);
      }
    }
    return deadClassNames;
  }

  /// Whether an unused [candidate] should be silently suppressed (never
  /// reported): a live freezed-union arm, an exempt `toJson` hook, a
  /// constructor removed with its already-dead class, an extension or its
  /// members (see [RemoveSafety.deadExtensions]), or an enum value reached
  /// only through `.values` iteration.
  bool isSuppressed(
    Candidate candidate,
    int index,
    Set<int> freezedUnionArms,
    Map<String, Set<String>> deadClassNames,
    RemoveSafety safety,
  ) {
    if (freezedUnionArms.contains(index)) {
      return true;
    }
    if (isExemptToJson(candidate)) {
      return true;
    }
    if (_isRemovedWithDeadClass(candidate, deadClassNames)) {
      return true;
    }
    // Used through its members, never by name.
    if (candidate.isExtension &&
        !safety.deadExtensions.contains(candidate.key)) {
      return true;
    }
    final containerKey = candidate.containerKey;
    if (containerKey == null) {
      return false;
    }
    if (candidate.isExtensionMember &&
        safety.deadExtensions.contains(containerKey)) {
      return true;
    }
    return candidate.isEnumValue &&
        safety.enumValuesIterated.contains(containerKey);
  }

  /// Whether [candidate] is a `toJson` hook that is never reported, because
  /// `jsonEncode` may call it.
  bool isExemptToJson(Candidate candidate) =>
      !options.reportToJson && isToJsonHook(candidate);

  /// Whether a dead [candidate] is real but must *not* be auto-removed, because
  /// doing so would break the build:
  ///
  /// * a class kept dead only by type patterns under `--also union-members`
  ///   (never constructed, only matched): deleting a sealed member and its
  ///   scattered `case`s is a source rewrite this tool won't attempt;
  /// * an enum value whose removal would empty a still-referenced enum;
  /// * the last constructor of a live class with `final` fields or
  ///   super-constructor forwarding;
  /// * a primary constructor or one of its declaring parameters.
  ///
  /// Each is surfaced so a human can act on it, but the remover leaves it — and
  /// anything coupled to it — entirely alone.
  ///
  /// Without [groupGuards], the two guards that block a whole group (every
  /// value of an enum, every constructor of a class) are skipped.
  bool isRemovalBlocked(
    Candidate candidate,
    List<Location> refs,
    RemoveSafety safety, {
    bool groupGuards = true,
  }) {
    final containerKey = candidate.containerKey;
    return (candidate.symbol.kind == .class$ &&
            options.unusedUnionMembers &&
            _classifier.isPatternMatchedClass(candidate, refs)) ||
        (groupGuards &&
            candidate.isEnumValue &&
            containerKey != null &&
            safety.emptiedEnums.contains(containerKey)) ||
        (groupGuards &&
            candidate.symbol.kind == .constructor &&
            containerKey != null &&
            safety.blockedCtorClasses.contains(containerKey)) ||
        _isHeaderDeclaration(candidate) ||
        _translations(candidate) != null;
  }

  /// Whether [candidate] is a member a subclass could override. A static
  /// member can't be overridden, though the server lists its namesakes in the
  /// subclasses as implementations of it. A declaring parameter is never
  /// removed anyway.
  bool canBeOverridden(Candidate candidate) => switch (candidate.symbol.kind) {
    .method || .property || .field =>
      candidate.container != null &&
          !candidate.isExtensionMember &&
          !_sources.isStatic(candidate.path, candidate.symbol) &&
          !_isHeaderDeclaration(candidate),
    _ => false,
  };

  String? hintFor(Candidate candidate) {
    if (_translations(candidate) case final t?) {
      return 'generated by gen-l10n; remove the message from ${t.arbFile} instead';
    }
    if (_isHeaderDeclaration(candidate)) {
      return candidate.symbol.kind == .constructor
          ? _primaryConstructorHint
          : _declaringParameterHint;
    }
    return candidate.isPreventInstantiationCtor
        ? _preventInstantiationHint
        : null;
  }

  UnusedDeclaration finding(
    Candidate candidate,
    String rootPath, {
    List<CoupledRemoval> coupledRemovals = const [],
    bool removalBlocked = false,
    String? hint,
    List<DeadReferrer> onlyReferencedFrom = const [],
  }) {
    final symbol = candidate.symbol;
    // An unnamed extension's selection range is its `on` type.
    final start = candidate.isUnnamedExtension
        ? symbol.range.start
        : symbol.selectionRange.start;
    final name = symbol.declarationName(candidate.container);
    // `extension on T` is no name to qualify members by.
    final container = candidate.isInUnnamedExtension
        ? null
        : candidate.container;
    return .new(
      name: name,
      kind: candidate.reportedKind,
      filePath: relativePosix(candidate.path, rootPath),
      // LSP positions are zero-based; report them one-based for humans.
      line: start.line + 1,
      column: start.character + 1,
      // A member of a private type is as private as the type, and no other
      // library can use an unnamed extension or its members.
      isPrivate: candidate.isPrivate,
      container: container,
      isEnumValue: candidate.isEnumValue,
      range: symbol.declarationRange,
      fullRange: candidate.outline.range.toDeclarationRange,
      coupledRemovals: coupledRemovals,
      removalBlocked: removalBlocked,
      hint: hint,
      onlyReferencedFrom: onlyReferencedFrom,
    );
  }

  Translations? _translations(Candidate candidate) =>
      translationsOf(candidate, options.translations, options.globRootPath);

  /// See [StructuralChecks.isDeclaredInTypeHeader].
  bool _isHeaderDeclaration(Candidate candidate) =>
      switch (candidate.symbol.kind) {
        .constructor || .field => _sources.isDeclaredInTypeHeader(candidate),
        _ => false,
      };

  /// Whether [candidate] goes with an already-dead class's own declaration —
  /// any constructor, or a declaring parameter — so a single removal is not
  /// reported twice.
  bool _isRemovedWithDeadClass(
    Candidate candidate,
    Map<String, Set<String>> deadClassNames,
  ) =>
      (candidate.symbol.kind == .constructor ||
          _isHeaderDeclaration(candidate)) &&
      (deadClassNames[candidate.path]?.contains(candidate.container) ?? false);
}
