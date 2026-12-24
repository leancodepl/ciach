import 'dart:async';
import 'dart:io';

import 'package:ciach/src/lsp/exceptions.dart';
import 'package:ciach/src/model/finder_result.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/log.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:pro_lsp/pro_lsp.dart' show Position;

final _log = Logger('ciach.finder');

/// The summary of the problems with the files and directories that can't be
/// read, so that code that only they use is reported as unused.
const usesNotCounted = 'Could not read these; uses in them are not counted.';

/// The fields of an [AnalysisProblem] that tell it from another one.
typedef _ProblemKey = ({
  String summary,
  String cause,
  String filePath,
  int? line,
  int? column,
  String? name,
});

/// Collects the [AnalysisProblem]s of one run. Code inside [collect] reports
/// through [recordProblem]; concurrent runs stay separate.
final class ProblemCollector {
  ProblemCollector(this.rootPath);

  /// Problem paths are relative to this.
  final String rootPath;

  final _problems = <_ProblemKey, AnalysisProblem>{};

  /// The problems, in order. One that is recorded several times, such as a
  /// file that can't be read at two stages of the run, is listed once.
  List<AnalysisProblem> get problems => .unmodifiable(_problems.values);

  static final _key = Object();

  /// Runs [body], collecting what it records.
  Future<T> collect<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_key: this});
}

/// Records a problem at [path] (absolute; [position] zero-based) for the
/// current run, and logs it at [Level.FINE].
void recordProblem(
  String summary,
  Object error, {
  required String path,
  Position? position,
  String? name,
}) {
  final collector = Zone.current[ProblemCollector._key] as ProblemCollector?;
  final (cause, detail) = switch (error) {
    LspRequestException(:final message, :final detail) => (message, detail),
    FileSystemException(:final message, :final osError) => (
      osError?.message ?? message,
      null,
    ),
    _ => ('$error', null),
  };
  final problem = AnalysisProblem(
    summary: summary,
    cause: cause,
    detail: detail,
    filePath:
        collector?.rootPath.let((root) => relativePosix(path, root)) ?? path,
    line: position?.line.let((line) => line + 1),
    column: position?.character.let((character) => character + 1),
    name: name,
  );
  collector?._problems.putIfAbsent((
    summary: problem.summary,
    cause: problem.cause,
    filePath: problem.filePath,
    line: problem.line,
    column: problem.column,
    name: problem.name,
  ), () => problem);
  _log.fine(problem);
}
