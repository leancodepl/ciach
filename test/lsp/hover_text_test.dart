/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

import 'package:checks/checks.dart';
import 'package:ciach/src/lsp/hover_text.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('declaringPackageIn', () {
    test('returns the SDK library that declares a constructor', () {
      check(
        declaringPackageIn('''
```dart
pragma(String name, [Object? options])
```
Declared in `pragma` in *dart:core*.
'''),
      ).equals('dart:core');
    });

    test('returns the SDK library that declares a class', () {
      check(
        declaringPackageIn('''
```dart
class JSExport
```
Declared in *dart:js_interop*.
---
Annotation to allow Dart classes to be wrapped with a JS object.
'''),
      ).equals('dart:js_interop');
    });

    test('reads the library that Dart 3.10 writes between underscores', () {
      check(
        declaringPackageIn('Declared in `JSExport` in _dart:_js_annotations_.'),
      ).equals('dart:_js_annotations');
    });

    test('returns the package of a `package:` library', () {
      check(
        declaringPackageIn(
          'Declared in *package:test_reflective_loader/test_reflective_loader.dart*.',
        ),
      ).equals('test_reflective_loader');
    });

    test('returns `null` for a hover without a "Declared in" line', () {
      check(
        declaringPackageIn('''
```dart
int x
```
'''),
      ).isNull;
    });

    test('returns `null` for a library outside any package', () {
      check(declaringPackageIn('Declared in *file:///a/b.dart*.')).isNull;
    });
  });
}
