import 'package:checks/checks.dart';
import 'package:ciach/src/settle/superclasses.dart';
import 'package:test/scaffolding.dart';

void main() {
  group('parameterListShape', () {
    test('reads the shape from the parameter list text', () {
      check(parameterListShape(null)).equals(.none);
      check(parameterListShape('')).equals(.none);
      check(parameterListShape('()')).equals(.none);
      check(parameterListShape('(int x)')).equals(.positional);
      check(parameterListShape('(int x, [int y])')).equals(.positional);
      check(parameterListShape('([int x])')).equals(.optionalPositional);
      check(parameterListShape('({int? x})')).equals(.named);
      check(parameterListShape('({required int x})')).equals(.named);
      check(parameterListShape('({super.key})')).equals(.named);
      check(parameterListShape('(int x, {int? y})')).equals(.positional);
      check(
        parameterListShape('(int x, {required int y})'),
      ).equals(.positional);
    });
  });
}
