/*
 * AI-Provenance:
 *   harness: Claude Code
 */

import 'dart:io';

import 'package:ciach/src/fetch/reference_fetch.dart';
import 'package:ciach/src/lsp/lsp_client.dart';
import 'package:ciach/src/source/field_references.dart';
import 'package:ciach/src/source/source_index.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Reads the references to a field as the analysis server sees them.
void main() {
  late Directory tempDir;
  late LspClient client;
  var files = 0;

  setUpAll(() async {
    tempDir = .systemTemp.createTempSync('ciach_field_references_');
    client = await LspClient.start();
    await client.initialize(tempDir.uri);
    await client.waitForAnalysisComplete();
  });

  tearDownAll(() async {
    await client.dispose();
    tempDir.deleteSync(recursive: true);
  });

  /// Returns, for each reference to the field `x` of the class `A` in which
  /// [members] are, in source order, whether it sets, copies or reads it.
  Future<List<String>> usesIn(String members) async {
    final source =
        '''
class A {
  int? x;
$members
}
''';
    final path = p.join(tempDir.path, 'lib${files++}.dart');
    final uri = File(path).uri;
    client.didOpen(uri, source);
    final sources = SourceIndex()..cacheLines(path, source.split('\n'));
    await sources.semanticTokensOf(client, path);
    final refs = await client.references(
      uri,
      const .new(line: 1, character: 7),
    );
    await ReferenceFetch(
      options: .new(rootPath: tempDir.path),
      sources: sources,
    ).fetchSelectionRangesAt(client, [
      for (final ref in refs) (path: path, position: ref.range.start),
    ]);
    refs.sort(
      (a, b) => sources
          .offsetOf(path, a.range.start)!
          .compareTo(sources.offsetOf(path, b.range.start)!),
    );
    final setters = refs.where(sources.setsField).toSet();
    return [
      for (final ref in refs)
        switch ((setters.contains(ref), sources.copiesField(ref, setters))) {
          (true, _) => 'set',
          (_, true) => 'copy',
          _ => 'read',
        },
    ];
  }

  Future<Map<String, List<String>>> usesInEach(
    Iterable<String> sources,
  ) async => {for (final source in sources) source: await usesIn(source)};

  test('tells which forms in a constructor only set the field', () async {
    const expected = {
      'A(this.x);': ['set'],
      'A({this.x = 1});': ['set'],
      'A({required this.x});': ['set'],
      'A(int v) : x = v;': ['set'],
      'A(int v) : this.x = v;': ['set'],
      'A(this.x) : assert(x != 1);': ['set', 'read'],
      'A({this.x}); A.b() : this(x: 1);': ['set', 'set'],
      'A({this.x}); factory A.b() = A;': ['set'],
    };

    expect(await usesInEach(expected.keys), expected);
  });

  test('tells which assignments only set the field', () async {
    const expected = {
      'void f() { x = 1; }': ['set'],
      'void f() { this.x = 1; }': ['set'],
      'void f(A a) { a.x = 1; }': ['set'],
      'void f(A? a) { a?.x = 1; }': ['set'],
      'void f(List<A> a) { a[0].x = 1; }': ['set'],
      'void f() { x\n    = 1; }': ['set'],
      'void f(A a) { a..x = 1; }': ['set'],
      'void f(A? a) { a?..x = 1..toString(); }': ['set'],
      'void f(bool b) { if (b) x = 1; }': ['set'],
      'int f() => x = 1;': ['read'],
      'void f() { print(x = 1); }': ['read'],
      'void f(int y) { y = x = 1; }': ['read'],
      'void f() { x ??= 1; }': ['read'],
      'bool f() => x == 1;': ['read'],
      'void f() { x; }': ['read'],
    };

    expect(await usesInEach(expected.keys), expected);
  });

  test('tells which compound assignments only set the field', () async {
    const operators = [
      '+=', '-=', '*=', '~/=', '%=', '&=', '|=', '^=', '<<=', '>>=', '>>>=', //
    ];

    expect(
      await usesInEach([for (final o in operators) 'void f() { x $o 1; }']),
      {
        for (final o in operators) 'void f() { x $o 1; }': ['set'],
      },
    );
  });

  test('tells which increments and decrements only set the field', () async {
    const expected = {
      'void f() { x++; }': ['set'],
      'void f() { x--; }': ['set'],
      'void f() { ++x; }': ['set'],
      'void f(A a) { --a.x; }': ['set'],
      'void f(A a) { a.x++; }': ['set'],
      'void f() { print(x++); }': ['read'],
      'void f() { print(++x); }': ['read'],
      'int f() => x--;': ['read'],
      'void f() { -x; }': ['read'],
    };

    expect(await usesInEach(expected.keys), expected);
  });

  test('tells which values copy the field into itself', () async {
    const constructor = 'A({this.x, int? y});';
    const expected = {
      'A f() => A(x: x);': ['set', 'copy'],
      'A f() => A(x: this.x);': ['set', 'copy'],
      'A f({int? x}) => A(x: x ?? this.x);': ['set', 'copy'],
      'A f({int? x, int? y}) => A(x: x ?? y ?? this.x);': ['set', 'copy'],
      'A f(int? v) => A(x: v == null ? this.x : v);': ['set', 'copy'],
      'A f(int? v) => A(x: v != null ? v : this.x);': ['set', 'copy'],
      'A f(int? v) => A(x: (v ?? this.x));': ['set', 'read'],
      'A f() => A(x: this.x ?? 1);': ['set', 'read'],
      'A f() => A(x: x! + 1);': ['set', 'read'],
      'A f() => A(x: x == null ? 1 : 2);': ['set', 'read'],
      'A f() => A(y: this.x);': ['read'],
      'A f() => A(x: 1, y: x);': ['set', 'read'],
      'A f() => A(x: g(this.x)); int? g(int? v) => v;': ['set', 'read'],
      'A f() => A(x: g(x: this.x)); int? g({int? x}) => x;': ['set', 'read'],
    };

    expect(
      await usesInEach([for (final f in expected.keys) '$constructor $f']),
      {
        for (final MapEntry(key: f, value: uses) in expected.entries)
          '$constructor $f': ['set', ...uses],
      },
    );
  });

  test('tells which assigned values copy the field into itself', () async {
    const expected = {
      'A.of(A a) : x = a.x;': ['set', 'copy'],
      'void f(A a) { x = a.x; }': ['set', 'copy'],
      'void f(A a) { a.x = x; }': ['set', 'copy'],
      'void f(A a) { a..x = x; }': ['set', 'copy'],
      'void f(A a) { x = a.x! + 1; }': ['set', 'read'],
      'void f(A a) { print(x = a.x); }': ['read', 'read'],
      'int? y; void f(A a) { y = a.x; }': ['read'],
    };

    expect(await usesInEach(expected.keys), expected);
  });

  test(
    'counts a pattern, a positional argument and a getter as reads',
    () async {
      const expected = {
        'int? f(A a) { final A(:x) = a; return x; }': ['read'],
        'int? f(A a) { final A(x: y) = a; return y; }': ['read'],
        'A(this.x); A f() => A(x);': ['set', 'read'],
        'int? get y => x;': ['read'],
        r"String f() => '$x';": ['read'],
      };

      expect(await usesInEach(expected.keys), expected);
    },
  );

  test('accepts the same references by their tokens', () async {
    // `maySetOrCopyField` saves the request for the selection ranges, so it
    // may accept a read but never refuse a reference that sets or copies.
    const source = '''
class A {
  A({this.x});
  int? x;
  A f(A a, {int? x}) {
    a..x = 1;
    ++a.x;
    this.x = a.x;
    return A(x: x == 1 ? this.x : x ?? this.x);
  }
}
''';
    final path = p.join(tempDir.path, 'lib${files++}.dart');
    client.didOpen(File(path).uri, source);
    final sources = SourceIndex()..cacheLines(path, source.split('\n'));
    await sources.semanticTokensOf(client, path);

    final refs = await client.references(
      File(path).uri,
      const .new(line: 2, character: 7),
    );

    expect(refs, hasLength(8));
    expect(refs.where((ref) => !sources.maySetOrCopyField(ref)), isEmpty);
  });
}
