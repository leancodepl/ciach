/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/cli/args.dart';
import 'package:test/test.dart';

void main() {
  final options = [for (final option in CiachOption.values) option.option];

  test('README.md lists every command-line option', () {
    final readme = File('README.md').readAsStringSync();
    // `--name`, or `--[no-]name` for a negatable flag.
    bool listed(String name) =>
        readme.contains(RegExp('--(\\[no-\\])?${RegExp.escape(name)}\\b'));
    final unlisted = [
      for (final option in options)
        if (option.argName case final name? when !listed(name)) '--$name',
    ];

    expect(unlisted, isEmpty);
  });

  test('help texts have no line breaks, which the parser adds itself', () {
    final broken = [
      for (final option in options)
        if (option.helpText case final help? when help.contains('\n'))
          option.argName ?? option.configKey,
    ];

    expect(broken, isEmpty);
  });
}
