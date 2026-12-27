/*
 * AI-Provenance:
 *   model: claude-fable-5-1
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

/// What can go wrong with the analysis server: one request fails or gets no
/// answer, the analysis restarts, or the whole process exits.
library;

import 'package:ciach/src/util/plural.dart';

/// One request failed; the server is still running.
class LspRequestException implements Exception {
  const LspRequestException(this.method, this.message, {this.detail});

  /// Parses a logged exception: message line, then stack trace.
  factory LspRequestException.fromLog(String method, String logged) {
    final newline = logged.indexOf('\n');
    return newline < 0
        ? .new(method, logged)
        : .new(
            method,
            logged.substring(0, newline),
            detail: logged.substring(newline + 1).trimRight(),
          );
  }

  /// The LSP method, e.g. `textDocument/references`.
  final String method;

  /// Why it failed, on one line.
  final String message;

  /// The server's stack trace, if logged.
  final String? detail;

  @override
  String toString() => 'The Dart analysis server failed $method: $message';
}

/// The analysis server never answered a request.
class UnansweredRequestException implements Exception {
  const UnansweredRequestException(this.method, this.timeout);

  /// The LSP method, e.g. `textDocument/references`.
  final String method;

  /// How long the client waited for the answer.
  final Duration timeout;

  String get message =>
      'The Dart analysis server did not answer `$method` within ${plural(timeout.inMinutes, 'minute', 'minutes')}. Run ciach again, and do not change the code while it runs.';

  @override
  String toString() => message;
}

/// The analysis server restarted the analysis of the code during the scan, so
/// some of its answers may leave uses out.
class AnalysisRestartedException implements Exception {
  const AnalysisRestartedException();

  String get message =>
      'The Dart analysis server restarted its analysis during the scan, because a file such as `pubspec.yaml` or `package_config.json` changed. Run ciach again, and do not change the code while it runs.';

  @override
  String toString() => message;
}

/// The analysis server exited unexpectedly.
class AnalysisServerExitedException implements Exception {
  const AnalysisServerExitedException({
    required this.executable,
    required this.exitCode,
    required this.stderr,
  });

  /// The `dart` the server was launched with.
  final String executable;

  final int exitCode;

  /// The server's stderr, trimmed.
  final String stderr;

  String get message =>
      '''
The Dart analysis server (`$executable language-server`) exited unexpectedly with code $exitCode.
${stderr.isEmpty ? 'It wrote nothing to stderr.' : 'Its stderr:\n$stderr'}''';

  @override
  String toString() => message;
}
