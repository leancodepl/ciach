import 'package:checks/checks.dart';
import 'package:ciach/src/settle/superclasses.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('`parameterListShape` reads the shape from the parameter list text', () {
    const expected = <String?, ParameterListShape>{
      null: .none,
      '': .none,
      '()': .none,
      '(int x)': .positional,
      '(int x, [int y])': .positional,
      '([int x])': .optionalPositional,
      '({int? x})': .named,
      '({required int x})': .named,
      '({super.key})': .named,
      '(int x, {int? y})': .positional,
      '(int x, {required int y})': .positional,
    };
    check({
      for (final list in expected.keys) list: parameterListShape(list),
    }).deepEquals(expected);
  });
}
