import 'package:ciach/src/collect/candidates.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/source/clause_entries.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';
import 'package:pro_lsp/pro_lsp.dart' show Location, Position, Range;

/// The source `--remove` would delete: each removable finding's
/// [UnusedDeclaration.fullRange] and its coupled removals. A reference inside
/// these spans keeps nothing alive, except the name of a type at the start of
/// its own entry in a `with` or `implements` clause.
final class DeadSpans {
  DeadSpans._(this._byPath);

  /// The spans of the findings `--remove` would delete, by absolute path.
  /// With [withReportOnly], the spans of the report-only findings are
  /// included, without their coupled removals, which stay in the code and
  /// aren't reported.
  factory DeadSpans.of(
    Iterable<UnusedDeclaration> findings,
    String rootPath, {
    bool withReportOnly = false,
  }) {
    final byPath = <String, List<_Span>>{};
    final absolutePaths = CachedMap<String, String>(
      (path) => absoluteUnder(path, rootPath),
    );
    for (final finding in findings) {
      if (finding.removalBlocked && !withReportOnly) {
        continue;
      }
      byPath.putIfAbsent(absolutePaths[finding.filePath], () => []).add((
        range: finding.fullRange.toRange,
        owner: finding,
        isClauseEntry: false,
      ));
      if (finding.removalBlocked) {
        continue;
      }
      for (final coupled in finding.coupledRemovals) {
        byPath.putIfAbsent(absolutePaths[coupled.filePath], () => []).add((
          range: coupled.fullRange.toRange,
          owner: finding,
          isClauseEntry: coupled.kind == clauseCutKind,
        ));
      }
    }
    return DeadSpans._(byPath);
  }

  static final empty = DeadSpans._(const {});

  final Map<String, List<_Span>> _byPath;

  /// The spans of each file by the lines that they are on, so that a lookup
  /// doesn't go through all the spans of the file.
  late final _byLine = CachedMap<String, Map<int, List<_Span>>>((path) {
    final byLine = <int, List<_Span>>{};
    if (_byPath[path] case final spans?) {
      for (final span in spans) {
        final Range(:start, :end) = span.range;
        for (var line = start.line; line <= end.line; line++) {
          (byLine[line] ??= []).add(span);
        }
      }
    }
    return byLine;
  });

  /// The spans that contain [position] in the file at [path].
  Iterable<_Span> _spansAt(String path, Position position) =>
      _byLine[path][position.line]?.where(
        (span) => span.range.contains(position),
      ) ??
      const [];

  /// How many findings these spans delete.
  int get length => {
    for (final spans in _byPath.values)
      for (final span in spans) span.owner,
  }.length;

  bool get isEmpty => _byPath.isEmpty;

  /// Whether the removal of a finding deletes something in the file at [path].
  bool areIn(String path) => _byPath.containsKey(path);

  bool covers(String path, Position position) =>
      ownerOf(path, position) != null;

  /// Returns [refs] without the ones inside these spans.
  List<Location> liveAmong(List<Location> refs) => isEmpty
      ? refs
      : refs
            .whereNot(
              (loc) => covers(SourceIndex.pathOf(loc.uri), loc.range.start),
            )
            .toList();

  /// The outermost finding whose removal deletes [position] in [path]. The
  /// name of a type at the start of its own clause entry, like `C` in
  /// `class A with C<T> {}`, has no owner.
  UnusedDeclaration? ownerOf(String path, Position position) {
    _Span? outermost;
    for (final span in _spansAt(path, position)) {
      // `--remove` deletes `C` with its entry, but if the name didn't count as
      // a reference, `C` would be reported as unused, and `--remove` would
      // leave the entry.
      if (!(span.isClauseEntry && position == span.range.start) &&
          (outermost == null || _isOutside(span.range, outermost.range))) {
        outermost = span;
      }
    }
    return outermost?.owner;
  }

  /// Every finding whose removal deletes [position] in [path]. Unlike
  /// [ownerOf], this includes the type whose clause entry starts at
  /// [position].
  Iterable<UnusedDeclaration> ownersOf(String path, Position position) => {
    for (final span in _spansAt(path, position)) span.owner,
  };

  /// The findings whose removal deletes one of [refs], in source order. A
  /// declaration with no other references is dead only because they are.
  List<DeadReferrer> referrersAmong(Iterable<Location> refs) {
    if (isEmpty) {
      return const [];
    }
    final owners = {
      for (final loc in refs)
        ?ownerOf(SourceIndex.pathOf(loc.uri), loc.range.start),
    }.sorted(compareByLocation);
    return [
      for (final owner in owners)
        (
          qualifiedName: owner.qualifiedName,
          filePath: owner.filePath,
          line: owner.line,
        ),
    ];
  }

  /// Whether another finding's removal deletes [finding] too.
  bool enclosesInAnother(UnusedDeclaration finding, String rootPath) =>
      ownersOf(
        absoluteUnder(finding.filePath, rootPath),
        finding.fullRange.toRange.start,
      ).whereNot((owner) => identical(owner, finding)).isNotEmpty;

  /// Returns [findings] without each member reported only because its class is
  /// unused. Removing the class removes the member, so the member is not
  /// reported separately.
  Map<Candidate, UnusedDeclaration> withoutEnclosed(
    Map<Candidate, UnusedDeclaration> findings,
    String rootPath,
  ) {
    if (isEmpty) {
      return findings;
    }
    final removable = DeadSpans.of(findings.values, rootPath);
    return {
      for (final MapEntry(key: candidate, value: finding) in findings.entries)
        if (finding.onlyReferencedFrom.isEmpty ||
            !removable.enclosesInAnother(finding, rootPath))
          candidate: finding,
    };
  }

  /// Whether [other] deletes the same source.
  bool sameAs(DeadSpans other) => _sameSource.equals(_byPath, other._byPath);

  /// Compares spans by range alone: each round's findings are new objects, so
  /// their owners never match.
  static final _sameSource = MapEquality<String, Iterable<_Span>>(
    values: UnorderedIterableEquality(EqualityBy((span) => span.range)),
  );

  /// Whether [a] is the outer of two spans that both contain a position: it
  /// starts earlier, or starts at the same place and ends later.
  static bool _isOutside(Range a, Range b) =>
      a.start.isBefore(b.start) ||
      (a.start == b.start && b.end.isBefore(a.end));
}

/// `isClauseEntry` is true for the span of a type's entry in a `with` or
/// `implements` clause, which starts with the type's name.
typedef _Span = ({Range range, UnusedDeclaration owner, bool isClauseEntry});
