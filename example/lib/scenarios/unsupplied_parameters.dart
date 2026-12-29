/*
 * AI-Provenance:
 *   model: claude-opus-5-6
 *   harness: Claude Code
 */

// Optional parameters that the code reads but that no call passes, so that
// they always have their default value. They are report-only. Scanned only by
// test/finder/unsupplied_parameters_test.dart.

// --- Reported ---

/// `indent` -> UNSUPPLIED; a call passes `end`.
void show(String text, {String end = '', int indent = 0}) =>
    print(' ' * indent + text + end);

/// `last` -> UNSUPPLIED, a positional parameter; a call passes `first`.
int count(List<int> items, [int first = 0, int? last]) =>
    items.sublist(first, last).length;

/// `onDone` -> UNSUPPLIED: `required` belongs to its function type.
void run({void Function({required int code})? onDone}) => onDone?.call(code: 0);

/// `depth` -> UNSUPPLIED: the call passes a `depth` to the function inside
/// the argument.
void nest(int value, {int depth = 0}) => print(value + depth);

int _level({int depth = 0}) => depth;

class Circle {
  /// `color` -> UNSUPPLIED: another constructor's `color` is passed.
  /// `radius` is passed.
  Circle({this.radius = 1, this.color = 'red'});

  Circle.colored({this.color = 'blue'}) : radius = 2;

  /// `width` -> UNSUPPLIED, also when `this(…)` passes it on.
  Circle.wide({int width = 3}) : this(radius: width);

  final int radius;
  final String color;

  /// `scale` -> UNSUPPLIED in a method.
  int area({int scale = 1}) => radius * radius * scale;

  /// `name` -> UNSUPPLIED in a static method.
  static String describe({String name = 'circle'}) => name;
}

/// `height` -> UNSUPPLIED, a declaring parameter of a primary constructor;
/// `unit` -> UNSUPPLIED, a plain one that a field initializer reads.
class Box({final int width = 1, final int height = 1, String unit = 'cm'}) {
  final String label = unit;
}

/// A call passes `_weight` by its public name, `weight`.
class Paint({final int _weight = 1}) {
  String get description => '$_weight';
}

class Brush {
  /// `_depth` -> UNSUPPLIED. A call passes `_color` as `color`.
  Brush({this._color = 'red', this._depth = 1});

  final String _color;
  final int _depth;

  String get description => '$_color$_depth';
}

extension Repeating on String {
  /// `separator` -> UNSUPPLIED in an extension method. The call of a
  /// `repeated` through `dynamic` below can't call this one.
  String repeated({String separator = ''}) => '$this$separator$this';
}

// --- Not reported ---

/// `required`, so every call passes it.
void demand({required int amount}) => print(amount);

/// Torn off below, so a function type calls it.
void tapped([int index = 0]) => print(index);

/// Torn off for `Function.apply`, which passes `volume`.
void ring({int volume = 1}) => print(volume);

/// Unread, so it is reported as never read instead.
void neverRead({int unread = 0}) => print('never read');

/// One call passes `[]`, which hides the arguments around it.
void gather(List<int> items, [int extra = 0]) => print(items.length + extra);

class Shape {
  /// The `super.edge` of `Square` passes `edge`, and the `super.of(…)` calls
  /// pass `tag` and `id`.
  Shape.of({this.id = 0, this.edge = 1, String tag = ''}) : name = tag;

  final int id;
  final int edge;
  final String name;

  /// The override gets `factor` from the call through `Square`.
  int sides({int factor = 1}) => factor;
}

class Square extends Shape {
  /// `super.edge` passes the value on, so it isn't reported either.
  Square({super.edge}) : super.of(tag: 'square');

  /// `super(…)` passes `id` on, as `super.id` does.
  // The long form is what this case covers.
  // ignore: use_super_parameters
  Square.long({int id = 4}) : super.of(id: id);

  @override
  int sides({int factor = 4}) => factor;
}

/// `id` is only passed to `super(…)`, in the body of a primary constructor. The
/// `id` of `renumber` is another parameter.
// The long form is what this case covers.
// ignore: use_super_parameters
class Triangle({int id = 3}) extends Shape {
  this : super.of(id: id);

  int renumber(int id) => id + 1;
}

/// `super.id` passes the value on for the constructors that redirect here.
class Pentagon({super.id}) extends Shape {
  this : super.of();

  /// `this(…)` passes `id` on to the superclass.
  Pentagon.redirected({int id = 5}) : this(id: id);

  /// `id` reaches the superclass through two redirections.
  Pentagon.twice({int id = 5}) : this.redirected(id: id);

  /// `edge` -> UNSUPPLIED: `this(…)` passes it to another parameter with an
  /// expression around it.
  Pentagon.computed({int edge = 5}) : this(id: edge + 1);
}

class Hexagon extends Shape {
  Hexagon([int id = 6, this.depth = 1]) : super.of(id: id);

  /// `id` reaches the superclass, as a positional argument.
  /// `depth` -> UNSUPPLIED: `this(…)` passes it to a field.
  Hexagon.redirected({int id = 6, int depth = 2}) : this(id, depth);

  final int depth;
}

abstract interface class Sink {
  void put({int value});
}

class Drain {
  /// `Both` inherits this method to implement `Sink.put`, and the call through
  /// `Sink` passes `value`.
  void put({int value = 0}) => print(value);
}

class Both extends Drain implements Sink {}

class Player {
  /// The call through `dynamic` passes `speed`.
  void play({int speed = 1}) => print(speed);

  void repeated({int times = 1}) => print(times);
}

class Greeter {
  /// A `call` method: an object passed as a function uses it too.
  void call({String name = ''}) => print(name);
}

class Target {
  /// A redirecting factory passes its parameters on.
  factory Target({int size}) = RealTarget;
}

class RealTarget implements Target {
  RealTarget({int size = 1}) {
    print(size);
  }
}

mixin Loud {}

class Speaker {
  /// The mixin application class `LoudSpeaker` copies this constructor.
  Speaker({int volume = 1}) {
    print(volume);
  }
}

class LoudSpeaker = Speaker with Loud;

class Whisperer {
  /// The mixin application class `LoudWhisperer` copies this constructor too.
  Whisperer({int volume = 1}) {
    print(volume);
  }
}

class LoudWhisperer = Whisperer /* a comment */ with Loud;

/// Kept by a marker, with its parameters.
// ciach:ignore
void keptByMarker({int extra = 0}) => print(extra);

/// Unused itself: reported as a function, not for its parameter.
void deadFunction({int extra = 0}) => print(extra);

// --- Uses ---

/// An entry point -> skipped; keeps the rest of the fixture live.
@pragma('vm:entry-point')
void useOptionalParameters({int code = 0}) {
  print(code);
  show('a');
  show('b', end: '!');
  print(count([1], 1));
  run();
  nest(_level(depth: 1));
  print(Circle(radius: 2).area());
  print(Circle.colored(color: 'green').color);
  print(Circle.wide().radius);
  print(Circle.describe());
  print(Box(width: 2).label);
  print(Box().height);
  print(Paint(weight: 2).description);
  print(Brush(color: 'blue').description);
  print('a'.repeated());
  demand(amount: 1);
  tapped();
  [1].forEach(tapped);
  ring();
  Function.apply(ring, const [], {#volume: 2});
  neverRead();
  gather([], 1);
  final shape = Square();
  print(shape.sides(factor: 2) + shape.edge);
  print(Square.long().name);
  print(Shape.of().sides());
  print(Triangle().renumber(1));
  print(Pentagon.redirected().edge);
  print(Pentagon.twice().edge);
  print(Pentagon.computed().edge);
  print(Hexagon.redirected().depth);
  Drain().put();
  final Sink sink = Both();
  sink.put(value: 1);
  Player()
    ..play()
    ..repeated();
  final dynamic player = Player();
  // The calls go through `dynamic` on purpose.
  // ignore: avoid_dynamic_calls
  player.play(speed: 2);
  // Another call through `dynamic`.
  // ignore: avoid_dynamic_calls
  player.repeated(times: 2);
  Greeter()();
  print(Target());
  print(RealTarget());
  print(Speaker());
  print(LoudSpeaker(volume: 2));
  print(Whisperer());
  print(LoudWhisperer(volume: 2));
  keptByMarker();
}
