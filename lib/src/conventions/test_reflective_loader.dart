import 'package:petitparser/petitparser.dart';

/// Returns whether `defineReflectiveTests` runs the method called [name],
/// either as a test or as a set-up or tear-down method
/// (test_reflective_loader 0.4.0+).
bool isReflectiveTestMethod(String name) => _testMethod.accept(name);

final _testMethod = [
  string('solo_').optional() &
      [string('test_'), string('fail_')].toChoiceParser(),
  string('skip_test_'),
  ([string('setUp'), string('tearDown')].toChoiceParser() &
          string('Class').optional())
      .end(),
].toChoiceParser();
