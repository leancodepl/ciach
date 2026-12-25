/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:checks/checks.dart';
import 'package:ciach_lints/src/prefer_named_regex_groups.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(PreferNamedRegexGroupsTest);
  });
}

/// The `Match` of the analyzer's mock SDK, which has no groups.
const _mockMatch = '''
abstract interface class Match {
  int get start;
}
''';

/// Stands in for [_mockMatch] with the members that read groups, and adds
/// `RegExpMatch`.
const _match = '''
abstract interface class Match {
  int get start;
  String? group(int group);
  String? operator [](int group);
  List<String?> groups(List<int> groupIndices);
}

abstract interface class RegExpMatch implements Match {
  String? namedGroup(String name);
}
''';

@reflectiveTest
class PreferNamedRegexGroupsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = PreferNamedRegexGroups();
    super.setUp();
    final core = sdkRoot
        .getFolder('lib')
        .getFolder('core')
        .getFile('core.dart');
    final content = core.readAsStringSync();
    check(content).contains(_mockMatch);
    core.writeAsStringSync(content.replaceFirst(_mockMatch, _match));
  }

  /// Checks that the first occurrence of [read] in [code] is flagged, and
  /// nothing else.
  Future<void> assertFlags(String code, String read) async {
    await assertDiagnostics(code, [lint(code.indexOf(read), read.length)]);
  }

  Future<void> test_indexIsFlagged() async {
    await assertFlags('''
String? f(RegExpMatch match) => match[1];
''', 'match[1]');
  }

  Future<void> test_groupIsFlagged() async {
    await assertFlags('''
String? f(RegExpMatch match) => match.group(2);
''', 'match.group(2)');
  }

  Future<void> test_groupsIsFlagged() async {
    await assertFlags('''
List<String?> f(RegExpMatch match) => match.groups([0, 2]);
''', 'match.groups([0, 2])');
  }

  Future<void> test_nullAwareReadsAreFlagged() async {
    await assertDiagnostics(
      '''
void f(RegExpMatch? match) {
  print(match?[1]);
  print(match?.group(1));
}
''',
      [lint(37, 9), lint(57, 15)],
    );
  }

  Future<void> test_cascadeIsFlagged() async {
    await assertFlags('''
void f(RegExpMatch match) {
  match..group(1);
}
''', '..group(1)');
  }

  Future<void> test_plainMatchIsFlagged() async {
    await assertFlags('''
String? f(Match match) => match[1];
''', 'match[1]');
  }

  Future<void> test_subclassOfMatchIsFlagged() async {
    await assertFlags('''
abstract class Custom implements RegExpMatch {}

String? f(Custom match) => match.group(1);
''', 'match.group(1)');
  }

  Future<void> test_groupZeroIsKept() async {
    await assertNoDiagnostics('''
void f(RegExpMatch match) {
  print(match[0]);
  print(match.group(0));
  print(match.groups([0]));
}
''');
  }

  Future<void> test_namedGroupIsKept() async {
    await assertNoDiagnostics('''
String? f(RegExpMatch match) => match.namedGroup('name');
''');
  }

  Future<void> test_groupByVariableIsKept() async {
    await assertNoDiagnostics('''
String? f(RegExpMatch match, int group) => match[group];
''');
  }

  Future<void> test_mapIndexIsKept() async {
    await assertNoDiagnostics('''
String? f(Map<int, String> map, List<String> list) => map[1] ?? list[1];
''');
  }

  Future<void> test_unrelatedClassNamedMatchIsKept() async {
    await assertNoDiagnostics('''
class Match {
  String? group(int group) => null;
  String? operator [](int group) => null;
}

void f(Match match) {
  print(match[1]);
  print(match.group(1));
}
''');
  }
}
