/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

const letImport = "import 'package:ciach/src/util/extensions.dart';\n\n";

/// An extension like the `let` of ciach.
const letExtension = '''
extension Let<T extends Object> on T {
  R let<R>(R Function(T it) transform) => transform(this);
}
''';

extension LetPackage on AnalysisRuleTest {
  /// Adds a `package:ciach` with only [letExtension] to the packages of the
  /// test.
  void addLetPackage() {
    newPackage('ciach').addFile('lib/src/util/extensions.dart', letExtension);
    writeTestPackageConfig2();
  }
}
