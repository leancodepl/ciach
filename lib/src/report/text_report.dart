/*
 * AI-Provenance:
 *   model: claude-opus-4-8
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/model/removal_result.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/report/annotations.dart';
import 'package:ciach/src/report/style.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';

/// The human-readable report: findings, extra sections, summary. Unless
/// [verbose], each problem cause lists at most [maxListed] locations.
String textReport(
  FinderResult result, {
  Style style = .plain,
  bool verbose = false,
  int maxListed = 10,
}) {
  final empty = result.allEmptyFiles;
  final variants = result.emptyVariants.toSet();
  return [
    ..._declarations(result.unused, .unused, style),
    ..._section('Empty files', empty.length, emptyFileContents, style, [
      for (final file in empty)
        [
          style.path(file),
          if (variants.contains(file)) style.caution('($emptyVariantNote)'),
        ].join('  '),
      '',
    ]),
    ..._section(
      'Referenced only from doc comments',
      result.docOnly.length,
      'not counted, never removed',
      style,
      _declarations(result.docOnly, .docOnly, style),
    ),
    ..._section(
      'Used only in tests',
      result.testOnly.length,
      'not counted, never removed',
      style,
      _declarations(result.testOnly, .testOnly, style),
    ),
    ..._section(
      'Recovered references',
      result.recoveredReferences.length,
      'missed by find-references; kept',
      style,
      _recovered(result.recoveredReferences, style),
      caution: true,
    ),
    ..._section(
      'Not analyzed',
      result.problems.length,
      'the analysis failed here',
      style,
      _problems(result.problems, style, verbose ? null : maxListed),
      caution: true,
    ),
    _summary(result, style),
  ].join('\n');
}

/// What `--remove` did; `null` [removal] means the user declined.
String removalReport(
  RemovalResult? removal, {
  int removed = 0,
  int blocked = 0,
  List<EmptiedContainer> emptied = const [],
  Iterable<String> notes = const [],
  Style style = .plain,
}) {
  if (removal == null) {
    return style.note('Skipped removal.');
  }
  final files = removal.filesChanged;
  final deleted = removal.deletedFiles;
  final sentences = [
    if (removed > 0)
      style.success(
        'Removed ${plural(removed, 'unused declaration', 'unused declarations')} from '
        '${plural(files, 'file', 'files')}.',
      ),
    if (blocked > 0)
      style.caution('$blocked left in place — unsafe to auto-remove.'),
    style.note('Run `dart format` to tidy up spacing.'),
  ];
  return [
    sentences.join(' '),
    if (deleted.isNotEmpty) ...[
      'Deleted ${plural(deleted.length, 'empty file', 'empty files')}:',
      for (final file in deleted) '  ${file.filePath}',
    ],
    if (removal.keptFiles case final kept when kept.isNotEmpty) ...[
      style.caution(
        'Kept ${plural(kept.length, 'empty file', 'empty files')} because files outside the scanned package name ${pluralWord(kept.length, 'it', 'them')} in an import, export or doc import:',
      ),
      ..._keptFiles(kept),
    ],
    if (removal.deferredFiles case final kept when kept.isNotEmpty) ...[
      style.caution(
        'Kept ${plural(kept.length, 'empty file', 'empty files')} because deferred imports name ${pluralWord(kept.length, 'it', 'them')}. To delete ${pluralWord(kept.length, 'it', 'them')}, remove those imports and all uses of their prefixes, such as `loadLibrary()`:',
      ),
      ..._keptFiles(kept),
    ],
    if (emptied.isNotEmpty) ...[
      style.caution(
        'Left ${plural(emptied.length, 'declaration', 'declarations')} empty because other code still uses them:',
      ),
      for (final (:filePath, :name) in emptied) '  $name ($filePath)',
    ],
    if (removal.leftComments case final comments when comments.isNotEmpty) ...[
      style.caution(
        'Kept ${plural(comments.length, 'comment', 'comments')} that sat right above removed code. Check whether ${comments.length == 1 ? 'it' : 'each'} still belongs:',
      ),
      for (final (:filePath, :line) in comments) '  $filePath:$line',
    ],
    for (final note in notes) '${style.heading('Note:')} $note',
  ].join('\n');
}

/// Each of the [kept] files, followed by the files that name it.
Iterable<String> _keptFiles(List<KeptFile> kept) => [
  for (final (:filePath, :namedIn) in kept) ...[
    '  $filePath',
    for (final path in namedIn) '    $path',
  ],
];

/// Returns a heading with the [count] of the findings in a section, followed by
/// the [lines] of the section, or nothing when it has no findings.
Iterable<String> _section(
  String title,
  int count,
  String meaning,
  Style style,
  Iterable<String> lines, {
  bool caution = false,
}) {
  if (count == 0) {
    return const [];
  }
  final heading = style.heading('$title ($count)');
  return [
    '${caution ? style.caution(heading) : heading} ${style.note('· $meaning')}',
    ...lines,
  ];
}

/// Returns the aligned lines of [decls], the findings of the kind [check], under
/// the files that they are in.
Iterable<String> _declarations(
  List<UnusedDeclaration> decls,
  Check check,
  Style style,
) sync* {
  for (final MapEntry(key: file, value: fileDecls)
      in decls.groupListsBy((d) => d.filePath).entries) {
    yield style.path(file);

    // Column widths for tidy alignment (each group is non-empty).
    final locWidth = fileDecls.map((d) => '${d.line}:${d.column}'.length).max;
    final kindWidth = fileDecls.map((d) => d.kind.label.length).max;

    for (final decl in fileDecls) {
      yield [
        '  ${style.position('${decl.line}:${decl.column}'.padRight(locWidth))}',
        style.kind(decl.kind.label.padRight(kindWidth)),
        decl.qualifiedName,
        style.note(decl.isPrivate ? '(private)' : '(public)'),
        ..._notes(decl, check, style),
      ].join('  ');
    }
    yield '';
  }
}

Iterable<String> _recovered(
  List<RecoveredReference> recovered,
  Style style,
) sync* {
  for (final MapEntry(key: file, value: inFile)
      in recovered.groupListsBy((r) => r.filePath).entries) {
    yield style.path(file);
    final locWidth = inFile.map((r) => '${r.line}:${r.column}'.length).max;
    for (final r in inFile) {
      yield [
        '  ${style.position('${r.line}:${r.column}'.padRight(locWidth))}',
        r.qualifiedName,
        style.position(
          'used at ${r.usageFilePath}:${r.usageLine}:${r.usageColumn}',
        ),
      ].join('  ');
    }
    yield '';
  }
}

/// Returns [problems] grouped by summary, cause, then file, with at most
/// [maxListed] of each cause. When [maxListed] is `null`, all of them are
/// listed, with a stack trace for each cause.
Iterable<String> _problems(
  List<AnalysisProblem> problems,
  Style style,
  int? maxListed,
) sync* {
  var hasDetail = false;
  for (final MapEntry(key: summary, value: ofSummary)
      in problems.groupListsBy((p) => p.summary).entries) {
    yield '  $summary';
    for (final MapEntry(key: cause, value: ofCause)
        in ofSummary.groupListsBy((p) => p.cause).entries) {
      yield '    ${style.failure(cause)}';
      final listed = ofCause.take(maxListed ?? ofCause.length).toList();
      for (final MapEntry(key: file, value: inFile)
          in listed.groupListsBy((p) => p.filePath).entries) {
        yield '    ${style.path(file)}';
        yield* _problemRows(inFile, style);
      }
      if (ofCause.length > listed.length) {
        yield style.note(
          '    … and ${ofCause.length - listed.length} more (-v lists them all)',
        );
      }
      final detail = ofCause.first.detail;
      hasDetail |= detail != null;
      if (detail != null && maxListed == null) {
        yield style.note('    Stack trace of the first:');
        yield style.note(
          detail.split('\n').map((line) => '      $line').join('\n'),
        );
      }
    }
  }
  if (hasDetail && maxListed != null) {
    yield style.note('  Likely a Dart SDK bug; -v shows the stack traces.');
  }
  yield '';
}

Iterable<String> _problemRows(List<AnalysisProblem> inFile, Style style) {
  final rows = inFile.where((p) => p.line != null).toList();
  final locWidth = rows
      .map((p) => '${p.line}:${p.column ?? 1}'.length)
      .maxOrNull;
  return [
    for (final p in rows)
      '      ${[style.position('${p.line}:${p.column ?? 1}'.padRight(locWidth!)), ?p.name].join('  ')}',
  ];
}

/// What the text report adds in parentheses after a finding.
List<String> _notes(UnusedDeclaration decl, Check check, Style style) => [
  if (decl.removalBlocked)
    style.caution('(unsafe to auto-remove — remove manually)'),
  if (decl.hint case final hint?) style.note('($hint)'),
  if (onlyReferencedFromNote(decl, check) case final referrers?)
    style.note('($referrers)'),
];

String _summary(FinderResult result, Style style) {
  final count = result.unused.length;
  final fileCount = result.unused.map((d) => d.filePath).toSet().length;
  final seconds = (result.elapsed.inMilliseconds / 1000).toStringAsFixed(1);
  final headline = count == 0
      ? style.success('No unused declarations found')
      : style.attention(
          'Found ${plural(count, 'unused declaration', 'unused declarations')} in '
          '${plural(fileCount, 'file', 'files')}',
        );
  final scanned = style.note(
    '(scanned ${plural(result.filesScanned, 'file', 'files')}, '
    '${plural(result.declarationsChecked, 'declaration', 'declarations')}, ${seconds}s)',
  );
  final sections = [
    if (result.allEmptyFiles.isNotEmpty)
      style.attention(
        plural(result.allEmptyFiles.length, 'empty file', 'empty files'),
      ),
    if (result.docOnly.isNotEmpty) '${result.docOnly.length} doc-only',
    if (result.testOnly.isNotEmpty) '${result.testOnly.length} test-only',
    if (result.recoveredReferences.isNotEmpty)
      style.caution('${result.recoveredReferences.length} recovered'),
    if (result.problems.isNotEmpty)
      style.caution('${result.problems.length} not analyzed'),
  ];
  return ['$headline $scanned', ...sections].join(style.note(' · '));
}
