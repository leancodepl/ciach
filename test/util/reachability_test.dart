import 'package:checks/checks.dart';
import 'package:ciach/src/util/reachability.dart';
import 'package:test/scaffolding.dart';

void main() {
  Use<int> use(int target, [List<int> containers = const []]) =>
      (target: target, containers: containers);

  test('a use from live code marks its target, and the chain behind it', () {
    check(
      unreached(
        {0, 1, 2},
        [
          use(0),
          use(1, [0]),
          use(2, [1]),
        ],
      ),
    ).isEmpty;
  });

  test('nothing marks a cycle no live code enters', () {
    check(
      unreached(
        {0, 1},
        [
          use(0, [1]),
          use(1, [0]),
        ],
      ),
    ).deepEquals({0, 1});
  });

  test('a cycle entered from live code is marked', () {
    check(
      unreached(
        {0, 1},
        [
          use(0, [1]),
          use(1, [0]),
          use(1),
        ],
      ),
    ).isEmpty;
  });

  test('a use inside nested nodes needs every container live', () {
    // 2 is used from inside 1, which sits inside 0; only 1 is reached.
    check(
      unreached(
        {0, 1, 2},
        [
          use(1),
          use(2, [0, 1]),
        ],
      ),
    ).deepEquals({0, 2});
    check(
      unreached(
        {0, 1, 2},
        [
          use(0),
          use(1),
          use(2, [0, 1]),
        ],
      ),
    ).isEmpty;
  });

  test('containers outside the dead set are live', () {
    check(
      unreached(
        {0},
        [
          use(0, [7]),
        ],
      ),
    ).isEmpty;
  });

  test('uses of nodes outside the dead set are ignored', () {
    check(
      unreached(
        {0},
        [
          use(5),
          use(0, [0]),
        ],
      ),
    ).deepEquals({0});
  });

  test('the order of the uses does not matter', () {
    final uses = [
      use(3, [2]),
      use(2, [1]),
      use(1, [0]),
      use(0),
    ];
    check(unreached({0, 1, 2, 3}, uses)).isEmpty;
    check(unreached({0, 1, 2, 3}, uses.reversed)).isEmpty;
  });
}
