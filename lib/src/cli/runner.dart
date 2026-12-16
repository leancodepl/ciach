/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:async';

import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/usage.dart';
import 'package:config/command.dart';

/// The context of a `ciach` run, named so its type arguments are written once.
typedef CiachContext = CommandContext<CiachOption<dynamic>, int>;

/// The `ciach` command: it resolves the command line, prints `--help` and the
/// usage errors, and hands a valid command line to [scan].
final class CiachRunner extends CommandRunner<CiachOption<dynamic>, int> {
  /// Writes `--help` to [out] and usage errors to [err], which default to
  /// stdout and stderr.
  CiachRunner({required this.scan, StringSink? out, StringSink? err})
    : super(
        'ciach',
        usageDescription,
        invocation: 'ciach [options] [path]',
        rootFooter: usageFooter(),
        options: CiachOption.values,
        usageOutput: UsageOutputHandler(
          sinks: .new(out: out, err: err),
          usageSettings: const .new(usageLineLength: 100),
        ),
      );

  /// Runs the scan that the command line in its `context` asks for, and
  /// returns the exit code.
  final FutureOr<int> Function(CiachContext context) scan;

  @override
  FutureOr<int> runAsLeaf(CiachContext context) => scan(context);
}
