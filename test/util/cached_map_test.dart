import 'package:checks/checks.dart';
import 'package:ciach/src/util/cached_map.dart';
import 'package:test/scaffolding.dart';

void main() {
  test('computes each value once', () {
    final computed = <String>[];
    final lengths = CachedMap<String, int>((key) {
      computed.add(key);
      return key.length;
    });
    check([lengths['ab'], lengths['abc'], lengths['ab']]).deepEquals([2, 3, 2]);
    check(computed).deepEquals(['ab', 'abc']);
  });

  test('caches a null value', () {
    var calls = 0;
    final values = CachedMap<String, int?>((_) {
      calls++;
      return null;
    });
    check([values['a'], values['a']]).deepEquals([null, null]);
    check(calls).equals(1);
  });

  test('lets a value read others', () {
    late final CachedMap<int, int> sums;
    sums = .new((n) => n == 0 ? 0 : n + sums[n - 1]);
    check(sums[4]).equals(10);
    check(sums[3]).equals(6);
  });

  test('get reads the cached value', () {
    var calls = 0;
    final lengths = CachedMap<String, int>((key) {
      calls++;
      return key.length;
    });
    check(['ab', 'ab'].map(lengths.get)).deepEquals([2, 2]);
    check(calls).equals(1);
  });

  test('keeps a set value and recomputes an invalidated one', () {
    var calls = 0;
    final values = CachedMap<String, int>((_) => ++calls);
    values['a'] = 7;
    check(values['a']).equals(7);
    values.invalidate('a');
    check(values['a']).equals(1);
  });
}
