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
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';
import 'package:yaml/yaml.dart';

/// The packages below the root, relative to it.
const _packages = ['example', 'website', 'tool/ciach_lints'];

void main() {
  test('every package depends on the root `leancode_lint` version', () {
    final rootVersion = _leancodeLintVersion('.');

    check({
      for (final package in _packages) package: _leancodeLintVersion(package),
    }).deepEquals({for (final package in _packages) package: rootVersion});
  });

  test('every package includes the root `analysis_options.yaml`', () {
    check({
      for (final package in _packages) package: _includedOptions(package),
    }).deepEquals({
      for (final package in _packages) package: 'analysis_options.yaml',
    });
  });
}

/// The path, relative to the root, of the file that the
/// `analysis_options.yaml` of [package] includes.
String? _includedOptions(String package) => switch (loadYaml(
  File(p.join(package, 'analysis_options.yaml')).readAsStringSync(),
)) {
  {'include': final String include} => p.normalize(p.join(package, include)),
  _ => null,
};

/// The `leancode_lint` constraint in the `pubspec.yaml` of [package], from
/// its dependencies or dev dependencies.
String? _leancodeLintVersion(String package) => switch (loadYaml(
  File(p.join(package, 'pubspec.yaml')).readAsStringSync(),
)) {
  {'dependencies': {'leancode_lint': final String version}} ||
  {'dev_dependencies': {'leancode_lint': final String version}} => version,
  _ => null,
};
