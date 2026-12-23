/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 */

// test_reflective_loader discovers tests by their `test_` prefix.
// ignore_for_file: non_constant_identifier_names

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:ciach_lints/src/avoid_empty_collection_fallback.dart';
import 'package:ciach_lints/src/type_arguments.dart';
import 'package:test/test.dart';
import 'package:test_reflective_loader/test_reflective_loader.dart';

void main() {
  defineReflectiveSuite(() {
    defineReflectiveTests(TypeArgumentsTest);
  });
}

/// Declarations that the snippets of the tests call.
const _declarations = '''
T pick<T>(T value) => value;
int length(String text) => text.length;
class Box<T> {
  Box(this.value);
  final T value;
}
class Plain {
  Plain([int? value]);
}
class Child extends Plain {
  Child() : super(1);
  Child.empty() : this();
}
class A {
  const A(int value);
}
''';

@reflectiveTest
class TypeArgumentsTest() extends AnalysisRuleTest {
  @override
  void setUp() {
    // `AnalysisRuleTest` needs a rule to set up, but these tests don't run
    // one.
    rule = AvoidEmptyCollectionFallback();
    super.setUp();
  }

  /// Returns whether [infersTypeArguments] holds for the first node whose
  /// source is [node] in [_declarations] followed by [code], after checking
  /// that the code compiles.
  Future<bool> infers(String code, String node) async {
    final source = '$_declarations$code';
    final file = newFile(testFile.path, source);
    final unit = await resolveFile(file.path);
    expect(unit.diagnostics, isEmpty);
    final finder = _NodeFinder(source.indexOf(node), node.length);
    unit.unit.accept(finder);
    expect(finder.found, isNotNull);
    return infersTypeArguments(finder.found);
  }

  /// Returns the [parameterTypeOf] the first `1` in [code], as source.
  Future<String?> parameterType(String code) async {
    final source = '$_declarations$code';
    final file = newFile(testFile.path, source);
    final unit = await resolveFile(file.path);
    expect(unit.diagnostics, isEmpty);
    final finder = _NodeFinder(source.lastIndexOf('1'), 1);
    unit.unit.accept(finder);
    return parameterTypeOf(finder.found! as Expression)?.getDisplayString();
  }

  Future<void> test_parameterTypeOfPositionalAndNamedArguments() async {
    expect(
      [
        await parameterType('final x = Plain(1);'),
        await parameterType(
          'void show({Object? value}) {} void f() => show(value: 1);',
        ),
        await parameterType('final x = pick<num>(1);'),
      ],
      ['int?', 'Object?', 'num'],
    );
  }

  Future<void> test_inferredCallAndOtherNodesHaveNoParameterType() async {
    expect(
      [
        await parameterType('final x = pick(1);'),
        await parameterType(
          'void show<T>({T? value}) {} void f() => show(value: 1);',
        ),
        await parameterType('final x = 1;'),
      ],
      [null, null, null],
    );
  }

  Future<void> test_genericCallWithoutTypeArgumentsInfersThem() async {
    expect(await infers('final int x = pick(1);', 'pick(1)'), isTrue);
  }

  Future<void> test_genericCallWithTypeArgumentsDoesNotInferThem() async {
    expect(await infers('final x = pick<int>(1);', 'pick<int>(1)'), isFalse);
  }

  Future<void> test_callOfNonGenericFunctionInfersNone() async {
    expect(await infers("final x = length('a');", "length('a')"), isFalse);
  }

  Future<void> test_genericConstructorWithoutTypeArgumentsInfersThem() async {
    expect(await infers('final x = Box(1);', 'Box(1)'), isTrue);
  }

  Future<void>
  test_genericConstructorWithTypeArgumentsDoesNotInferThem() async {
    expect(await infers('final x = Box<int>(1);', 'Box<int>(1)'), isFalse);
  }

  Future<void> test_constructorOfNonGenericClassInfersNone() async {
    expect(await infers('final x = Plain();', 'Plain()'), isFalse);
  }

  Future<void> test_dotShorthandConstructorOfGenericClassInfersThem() async {
    expect(await infers('final Box<int> x = .new(1);', '.new(1)'), isTrue);
  }

  Future<void> test_dotShorthandConstructorOfNonGenericClassInfersNone() async {
    expect(await infers('final Plain x = .new();', '.new()'), isFalse);
  }

  Future<void> test_superConstructorCallInfersNone() async {
    expect(await infers('', 'super(1)'), isFalse);
  }

  Future<void> test_redirectingConstructorCallInfersNone() async {
    expect(await infers('', 'this()'), isFalse);
  }

  Future<void> test_annotationIsTakenToInferThem() async {
    expect(await infers('@A(1)\nvoid f() {}', '@A(1)'), isTrue);
  }
}

/// Finds the outermost node that starts at [offset] and has [length].
class _NodeFinder(final int offset, final int length)
    extends GeneralizingAstVisitor<void> {
  AstNode? found;

  @override
  void visitNode(AstNode node) {
    if (node.offset == offset && node.length == length) {
      found ??= node;
    }
    super.visitNode(node);
  }
}
