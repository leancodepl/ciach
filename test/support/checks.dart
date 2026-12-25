/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// Expectations that `package:checks` lacks, and the properties that several
/// test files check.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:config/config.dart' show UsageException;

extension IterableLacks<T> on Subject<Iterable<T>> {
  void doesNotContain(T element) => not(.it()..contains(element));
}

extension StringLacks on Subject<String> {
  void doesNotContain(Pattern pattern) => not(.it()..contains(pattern));
}

extension FormatExceptionMessage on Subject<FormatException> {
  Subject<String> get message => has('message', (e) => e.message);
}

extension UsageExceptionMessage on Subject<UsageException> {
  Subject<String> get message => has('message', (e) => e.message);
}

/// Checks [result], and shows its output when a check fails.
Subject<ProcessResult> checkProcess(ProcessResult result) =>
    check(result, because: '${result.stdout}\n${result.stderr}');

extension ProcessResultChecks on Subject<ProcessResult> {
  Subject<int> get exitCode => has('exitCode', (r) => r.exitCode);
  Subject<String> get stdout => has('stdout', (r) => r.stdout as String);
  Subject<String> get stderr => has('stderr', (r) => r.stderr as String);
}

extension ConfigFileChecks on Subject<ConfigFile> {
  Subject<String?> get path => has('path', (c) => c.path);
  Subject<Map<String, Object?>> get settings =>
      has('settings', (c) => c.settings);
  Subject<String?> get directoryAbove =>
      has('directoryAbove', (c) => c.directoryAbove);
  Subject<bool> get ignored => has('ignored', (c) => c.ignored);
}

extension FinderResultChecks on Subject<FinderResult> {
  Subject<List<UnusedDeclaration>> get unused => has('unused', (r) => r.unused);
  Subject<List<UnusedDeclaration>> get docOnly =>
      has('docOnly', (r) => r.docOnly);
  Subject<List<AnalysisProblem>> get problems =>
      has('problems', (r) => r.problems);
  Subject<List<EmptiedContainer>> get emptiedContainers =>
      has('emptiedContainers', (r) => r.emptiedContainers);
}

extension AnalysisProblemChecks on Subject<AnalysisProblem> {
  Subject<String?> get name => has('name', (p) => p.name);
  Subject<String> get location => has('location', (p) => p.location);
  Subject<String> get summary => has('summary', (p) => p.summary);
  Subject<String> get cause => has('cause', (p) => p.cause);
  Subject<String?> get detail => has('detail', (p) => p.detail);
}

extension AnalysisProblemsChecks on Subject<List<AnalysisProblem>> {
  Subject<Iterable<({String? name, String location})>> get namesAndLocations =>
      has(
        'namesAndLocations',
        (ps) => ps.map((p) => (name: p.name, location: p.location)),
      );
}

extension UnusedDeclarationChecks on Subject<UnusedDeclaration> {
  Subject<SymbolKind> get kind => has('kind', (d) => d.kind);
  Subject<bool> get removalBlocked =>
      has('removalBlocked', (d) => d.removalBlocked);
  Subject<List<CoupledRemoval>> get coupledRemovals =>
      has('coupledRemovals', (d) => d.coupledRemovals);
  Subject<String?> get hint => has('hint', (d) => d.hint);
}

extension UnusedDeclarationsChecks on Subject<Iterable<UnusedDeclaration>> {
  Subject<Iterable<String>> get qualifiedNames =>
      has('qualifiedNames', (ds) => ds.map((d) => d.qualifiedName));

  /// The findings that `--remove` leaves in place.
  Subject<Iterable<UnusedDeclaration>> get blocked =>
      has('blocked', (ds) => ds.where((d) => d.removalBlocked));
}

extension RemovalResultChecks on Subject<RemovalResult> {
  Subject<List<DeletedFile>> get deletedFiles =>
      has('deletedFiles', (r) => r.deletedFiles);
  Subject<List<KeptFile>> get keptFiles => has('keptFiles', (r) => r.keptFiles);
}
