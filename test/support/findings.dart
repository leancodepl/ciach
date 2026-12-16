/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Findings and run results with defaults, for the tests of the reports.
library;

import 'package:ciach/ciach.dart';

/// A dead finding that another finding is only referenced from.
const DeadReferrer root = (
  qualifiedName: '_root',
  filePath: 'lib/a.dart',
  line: 1,
);

/// A second dead referrer, in another file than [root].
const DeadReferrer other = (
  qualifiedName: '_other',
  filePath: 'lib/b.dart',
  line: 7,
);

/// A run that found [unused] and the other lists, in 3 files with 10
/// declarations, in [elapsed].
FinderResult resultWith(
  List<UnusedDeclaration> unused, {
  List<UnusedDeclaration> docOnly = const [],
  List<UnusedDeclaration> testOnly = const [],
  List<String> emptyFiles = const [],
  List<String> emptyVariants = const [],
  List<RecoveredReference> recoveredReferences = const [],
  List<AnalysisProblem> problems = const [],
  Duration elapsed = const .new(seconds: 1),
}) => .new(
  unused: unused,
  docOnly: docOnly,
  testOnly: testOnly,
  filesScanned: 3,
  declarationsChecked: 10,
  elapsed: elapsed,
  emptyFiles: emptyFiles,
  emptyVariants: emptyVariants,
  recoveredReferences: recoveredReferences,
  problems: problems,
);

RecoveredReference warning({
  String name = 'baz',
  String? container = 'A',
  String filePath = 'lib/a.dart',
  int line = 4,
  int column = 7,
  String usageFilePath = 'lib/b.dart',
  int usageLine = 9,
  int usageColumn = 2,
}) => .new(
  name: name,
  container: container,
  filePath: filePath,
  line: line,
  column: column,
  usageFilePath: usageFilePath,
  usageLine: usageLine,
  usageColumn: usageColumn,
);

AnalysisProblem problem({
  String summary = 'Could not find the references; kept.',
  String cause = 'Null check operator used on a null value',
  String filePath = 'lib/a.dart',
  int? line = 3,
  int? column = 5,
  String? name = 'A.foo',
  String? detail = '#0      Foo.bar',
}) => .new(
  summary: summary,
  cause: cause,
  filePath: filePath,
  line: line,
  column: column,
  name: name,
  detail: detail,
);

UnusedDeclaration decl({
  String name = 'foo',
  SymbolKind kind = .function,
  String filePath = 'lib/a.dart',
  int line = 3,
  int column = 5,
  bool isPrivate = false,
  String? container,
  bool removalBlocked = false,
  String? hint,
  List<DeadReferrer> onlyReferencedFrom = const [],
}) => .new(
  name: name,
  kind: kind,
  filePath: filePath,
  line: line,
  column: column,
  isPrivate: isPrivate,
  container: container,
  removalBlocked: removalBlocked,
  hint: hint,
  onlyReferencedFrom: onlyReferencedFrom,
  range: (
    startLine: line - 1,
    startColumn: column - 1,
    endLine: line - 1,
    endColumn: column - 1 + name.length,
  ),
);
