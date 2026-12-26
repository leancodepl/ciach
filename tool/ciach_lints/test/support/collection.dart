/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

/// A stand-in for `package:collection`, and the predicates that the tests of
/// the collection lints pass to its methods.
library;

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

const collectionImport = "import 'package:collection/collection.dart';\n\n";

/// Declarations that the snippets of the tests use. The analyzer's mock SDK
/// has no `Iterable.any` or `Iterable.every`, so an extension stands in for
/// them.
const predicates = '''
bool odd(int x) => x.isOdd;
final seen = <int>{};

extension AnyAndEvery<T> on Iterable<T> {
  bool any(bool Function(T element) test) => where(test).isNotEmpty;
  bool every(bool Function(T element) test) =>
      where(test).length == length;
}
''';

extension CollectionPackage on AnalysisRuleTest {
  /// Adds the stand-in `package:collection` to the packages of the test.
  void addCollectionPackage() {
    newPackage('collection').addFile('lib/collection.dart', '''
extension IterableExtension<T> on Iterable<T> {
  bool none(bool Function(T element) test) => where(test).isEmpty;
  Iterable<T> whereNot(bool Function(T element) test) =>
      where((element) => !test(element));
  T? firstWhereOrNull(bool Function(T element) test) =>
      where(test).isEmpty ? null : where(test).first;
}
''');
    writeTestPackageConfig2();
  }
}
