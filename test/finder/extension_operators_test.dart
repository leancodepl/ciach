/*
 * AI-Provenance:
 *   harness: Claude Code
 */

@Timeout(Duration(minutes: 5))
library;

import 'package:test/test.dart';

import '../support/find_unused.dart';

void main() {
  test(
    'keeps an operator of an extension whose uses the same operator of a less specific extension would take over',
    () async {
      expect(
        await findUnusedIn(
          library: '''
extension OnIterable on Iterable<int> {
  int operator +(int other) => 1;
  int operator -() => 1;
  bool operator <(int other) => false;
  int operator [](String key) => 1;
  void operator []=(String key, int value) {}
  int operator *(int other) => 1;
}

extension OnSet on Set<int> {
  int operator +(int other) => 2;
  int operator -() => 2;
  int operator -(int other) => 2;
  bool operator <(int other) => true;
  int operator [](String key) => 2;
  void operator []=(String key, int value) {}
  int operator *(int other) => 2;
}

extension Generic<T> on List<T> {
  int operator <<(T other) => 1;
}

extension GenericNumbers<T extends num> on List<T> {
  int operator <<(T other) => 2;
}
''',
          main: '''
import 'package:ops/ops.dart' as ops;
import 'package:ops/ops.dart';

void main() {
  final set = {1};
  print([set + 1, -set, set['a'], [1] << 1]);
  set['a'] = 1;
  if (set case < 1) {
    print('less');
  }

  print([
    ops.OnIterable(set) + 1,
    -ops.OnIterable(set),
    ops.OnIterable(set)['a'],
    ops.OnIterable(set) < 1,
  ]);
  ops.OnIterable(set)['a'] = 1;
  print(['a'] << 'a');
}
''',
        ),
        {'OnIterable.*', 'OnSet.*', 'OnSet.-'},
      );
    },
  );

  test(
    'keeps an operator of a class whose uses the same operator of an extension would take over',
    () async {
      expect(
        await findUnusedIn(
          library: '''
class Amount {
  const Amount();

  int operator +(Amount other) => 1;
  int operator -(Amount other) => 1;
}

extension AmountOperators on Amount {
  int operator +(Amount other) => 2;
}

enum Level {
  low;

  int operator %(int other) => 1;
}

extension OnEnum on Enum {
  int operator %(int other) => 2;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() {
  print(const Amount() + const Amount());
  print(AmountOperators(const Amount()) + const Amount());
  print([Level.low % 1, OnEnum(Level.low) % 1]);
}
''',
        ),
        {'Amount.-'},
      );
    },
  );

  test(
    'keeps an operator whose uses an extension in a generated file would take over',
    () async {
      expect(
        await findUnusedIn(
          library: '''
extension OnSet on Set<int> {
  int operator +(int other) => 2;
  int operator -(int other) => 2;
}
''',
          files: {
            'lib/generated.g.dart': '''
extension OnIterable on Iterable<int> {
  int operator +(int other) => 1;
}
''',
          },
          main: '''
import 'package:ops/generated.g.dart';
import 'package:ops/ops.dart';

void main() => print({1} + 1);
''',
        ),
        {'OnSet.-'},
      );
    },
  );

  test(
    'reports an unused operator of a class when an extension type uses the same operator',
    () async {
      expect(
        await findUnusedIn(
          library: '''
extension type Meters(int value) {
  Meters operator +(Meters other) => other;
}

class Label {
  const Label();

  Label operator +(Label other) => this;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print([Meters(1) + Meters(2), const Label()]);
''',
        ),
        {'Label.+'},
      );
    },
  );

  test(
    'keeps an operator whose uses an extension on a type alias, a record, a function type, a type parameter, `Object?` or a nullable class would take over',
    () async {
      expect(
        await findUnusedIn(
          library: '''
typedef Numbers = Iterable<int>;

extension OnAlias on Numbers {
  int operator +(int other) => 1;
}

extension OnSet on Set<int> {
  int operator +(int other) => 2;
}

extension OnRecord on (num, num) {
  int operator -(int other) => 1;
}

extension OnIntRecord on (int, int) {
  int operator -(int other) => 2;
}

extension OnFunction on Function {
  int operator *(int other) => 1;
}

extension OnIntFunction on int Function() {
  int operator *(int other) => 2;
}

extension OnTypeParameter<T extends num> on T {
  int operator <<(String other) => 1;
}

extension OnAnything on Object? {
  int operator <<(String other) => 2;
}

class Label {}

extension OnNull on Null {
  int operator ~/(int other) => 1;
}

extension OnNullable on Label? {
  int operator ~/(int other) => 2;
}
''',
          main: '''
import 'package:ops/ops.dart';

int one() => 1;

void main() => print([
  {1} + 1,
  OnAlias({1}) + 1,
  (1, 2) - 1,
  OnRecord((1, 2)) - 1,
  one * 1,
  OnFunction(one) * 1,
  1.5 << 'a',
  OnAnything(1.5) << 'a',
  null ~/ 1,
  OnNullable(null) ~/ 1,
]);
''',
        ),
        isEmpty,
      );
    },
  );

  test(
    'keeps an operator of a class that a subclass inherits when an extension on an interface of the subclass has the same operator',
    () async {
      expect(
        await findUnusedIn(
          library: '''
abstract class Interface {}

class Base {
  const Base();

  int operator +(int other) => 1;
}

class Both extends Base implements Interface {
  const Both();
}

extension OnInterface on Interface {
  int operator +(int other) => 2;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print([const Both() + 1, OnInterface(const Both()) + 1]);
''',
        ),
        isEmpty,
      );
    },
  );

  test(
    'reports the unused operators of a class and an extension when extensions on other types use the same operators',
    () async {
      expect(
        await findUnusedIn(
          library: '''
extension OnIterable on Iterable<int> {
  int operator +(int other) => 1;
  int operator -() => 1;
}

extension OnLabel on Label {
  int operator -() => 1;
  int get length => 1;
}

class Label {
  const Label();

  int operator +(int other) => 1;
}
''',
          main: '''
import 'package:ops/ops.dart';

void main() => print([{1} + 1, -{1}, const Label().length]);
''',
        ),
        {'Label.+', 'OnLabel.-'},
      );
    },
  );
}
