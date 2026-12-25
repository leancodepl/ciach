/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

/// Checks that every package in the repository runs the same lint rules and
/// plugins: it depends on the root's `leancode_lint` version and includes the
/// root `analysis_options.yaml`.
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';
import 'package:yaml/yaml.dart';

/// The packages below the root, relative to it.
const _packages = ['example', 'website', 'tool/ciach_lints'];

void main() {
  final rootVersion = _leancodeLintVersion('.');

  for (final package in _packages) {
    group('`$package`', () {
      test('depends on the root `leancode_lint` version', () {
        check(_leancodeLintVersion(package)).equals(rootVersion);
      });

      test('includes the root `analysis_options.yaml`', () {
        final options = loadYaml(
          File(p.join(package, 'analysis_options.yaml')).readAsStringSync(),
        );
        final include = switch (options) {
          {'include': final String include} => include,
          _ => null,
        };

        check(
          include?.let((path) => p.normalize(p.join(package, path))),
        ).equals('analysis_options.yaml');
      });
    });
  }
}

/// The `leancode_lint` constraint in the `pubspec.yaml` of [package], from
/// its dependencies or dev dependencies.
String? _leancodeLintVersion(String package) => switch (loadYaml(
  File(p.join(package, 'pubspec.yaml')).readAsStringSync(),
)) {
  {'dependencies': {'leancode_lint': final String version}} ||
  {'dev_dependencies': {'leancode_lint': final String version}} => version,
  _ => null,
};
