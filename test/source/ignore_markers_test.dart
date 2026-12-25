import 'package:checks/checks.dart';
import 'package:ciach/src/source/ignore_markers.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:test/scaffolding.dart';

void main() {
  /// The marker keeping a declaration that starts on [start] and is named on
  /// [nameLine], with every line one-based.
  MarkerAt? keeping(String source, int start, [int? nameLine]) =>
      IgnoreMarkers.parse(source)
          .keeping(start: start - 1, nameLine: (nameLine ?? start) - 1)
          ?.let((kept) => (line: kept.line + 1, marker: kept.marker));

  group('// ciach:ignore', () {
    test('on a line of its own keeps the declaration on the next line', () {
      const source = '''
// ciach:ignore
void kept() {}
void notKept() {}
''';
      check(keeping(source, 2)).equals((line: 1, marker: 'ciach:ignore'));
      check(keeping(source, 3)).isNull;
    });

    test('keeps a declaration among its doc comment and annotations', () {
      const source = '''
/// Docs.
// ciach:ignore
@deprecated
void kept() {}
''';
      check(keeping(source, 1, 4)).equals((line: 2, marker: 'ciach:ignore'));
    });

    test('above the doc comment keeps the declaration', () {
      const source = '''
// ciach:ignore
/// Docs.
void kept() {}
''';
      check(keeping(source, 2, 3)).equals((line: 1, marker: 'ciach:ignore'));
    });

    test('keeps the declaration after an interpolation', () {
      const source = r'''
final raw = '${path.replaceAll(r'\', '/')}';
final comment = '${name /* it's optional */}';
// ciach:ignore
void kept() {}
''';
      check(keeping(source, 4)).equals((line: 3, marker: 'ciach:ignore'));
    });

    test('keeps nothing across a blank line', () {
      const source = '''
// ciach:ignore

void notKept() {}
''';
      check(keeping(source, 3)).isNull;
    });

    test('after code keeps the declaration named on its line only', () {
      const source = '''
void kept() {} // ciach:ignore
void notKept() {}
''';
      check(keeping(source, 1)).equals((line: 1, marker: 'ciach:ignore'));
      check(keeping(source, 2)).isNull;
    });

    test('takes free text after the marker', () {
      const source = '''
// ciach:ignore kept for the widgetbook
void kept() {}
''';
      check(keeping(source, 2)).equals((line: 1, marker: 'ciach:ignore'));
    });
  });

  group('// ciach:ignore-start and -end', () {
    test('keep every declaration named between them', () {
      const source = '''
void before() {}
// ciach:ignore-start
void first() {}
class Kept {
  void member() {}
}
// ciach:ignore-end
void after() {}
''';
      check(keeping(source, 1)).isNull;
      check(keeping(source, 3)).equals((line: 2, marker: 'ciach:ignore-start'));
      check(keeping(source, 5)).equals((line: 2, marker: 'ciach:ignore-start'));
      check(keeping(source, 8)).isNull;
    });

    test('an unclosed range runs to the end of the file, with an issue', () {
      final markers = IgnoreMarkers.parse('''
// ciach:ignore-start
void kept() {}
''');
      check(markers)
        ..has('keeping', (m) => m.keeping(start: 1, nameLine: 1)).isNotNull()
        ..issues.deepEquals([
          (
            line: 0,
            message:
                '`// ciach:ignore-start` without a `// ciach:ignore-end`; it runs to the end of the file',
          ),
        ]);
    });

    test('a stray end and a nested start are issues', () {
      final markers = IgnoreMarkers.parse('''
// ciach:ignore-end
// ciach:ignore-start
// ciach:ignore-start
// ciach:ignore-end
''');
      check(markers.issues)
        ..has('lines', (l) => l.map((issue) => issue.line)).deepEquals([0, 2])
        ..has(
          'last.message',
          (l) => l.last.message,
        ).equals('`// ciach:ignore-start` inside the range opened on line 2');
    });
  });

  test('// ciach:ignore-file keeps the file', () {
    const marked = '''
void f() {}
// ciach:ignore-file
''';
    check(IgnoreMarkers.parse(marked).ignoresFile).isTrue;
    check(IgnoreMarkers.parse('void f() {}').ignoresFile).isFalse;
  });

  test('an unknown marker is an issue', () {
    final markers = IgnoreMarkers.parse('''
// ciach:ignroe
void f() {}
''');
    check(markers)
      ..isEmpty.isTrue
      ..has(
        'issues.single.message',
        (i) => i.issues.single.message,
      ).startsWith('unknown marker `ciach:ignroe`');
  });

  test('a marker in a doc comment, a block comment or a string is text', () {
    const source = '''
/// ciach:ignore
void a() {}
/* ciach:ignore */
void b() {}
const text = """
// ciach:ignore-file
""";
void c() {}
''';
    final markers = IgnoreMarkers.parse(source);
    check(markers)
      ..isEmpty.isTrue
      ..ignoresFile.isFalse
      ..issues.isEmpty;
  });

  test('a marker in commented-out code is text', () {
    const source = '''
/*
// ciach:ignore-file
// ciach:ignore
void old() {}
*/
void f() {}
''';
    final markers = IgnoreMarkers.parse(source);
    check(markers)
      ..ignoresFile.isFalse
      ..isEmpty.isTrue;
  });

  test('punctuation may follow a marker', () {
    const source = '''
// ciach:ignore: kept for the widgetbook
void kept() {}
''';
    check(keeping(source, 2)).equals((line: 1, marker: 'ciach:ignore'));
  });

  test('a marker after a block comment on the same line counts', () {
    const source = '''
void kept() {} /* legacy */ // ciach:ignore
''';
    check(keeping(source, 1)).equals((line: 1, marker: 'ciach:ignore'));
  });

  test('every marker keeping a declaration is among its keepers', () {
    final markers = IgnoreMarkers.parse('''
// ciach:ignore-start
// ciach:ignore
void kept() {}
// ciach:ignore-end
''');
    check(markers.keepers(start: 2, nameLine: 2)).deepEquals([
      (line: 1, marker: 'ciach:ignore'),
      (line: 0, marker: 'ciach:ignore-start'),
    ]);
  });

  test('a mention of ciach that is no marker is ignored', () {
    final markers = IgnoreMarkers.parse('''
// ciach: the tool
void f() {}
''');
    check(markers)
      ..isEmpty.isTrue
      ..issues.isEmpty;
  });
}

extension on Subject<IgnoreMarkers> {
  Subject<bool> get isEmpty => has('isEmpty', (m) => m.isEmpty);
  Subject<bool> get ignoresFile => has('ignoresFile', (m) => m.ignoresFile);
  Subject<List<MarkerIssue>> get issues => has('issues', (m) => m.issues);
}
