/*
 * AI-Provenance:
 *   model: claude-opus-5-5
 *   harness: Claude Code
 *   plugins:
 *     - lean-ai-provenance
 *   skills:
 *     - mark-ai-provenance
 */

// Parameters that the body of a function, method or constructor never reads.
// They are reported when only calls use the function; a signature that an
// override, a subtype or a tear-off fixes stays. Scanned only by
// test/finder/unused_parameters_test.dart.

// The fixture holds unused parameters for ciach to find.
// ignore_for_file: avoid_unused_constructor_parameters

// --- Reported ---

/// `level` -> UNUSED; `message` is read.
void log(String message, int level) => print(message);

/// `unused` -> UNUSED in a private function.
int _sum(int a, int b, int unused) => a + b;

/// `strict` -> UNUSED, an optional positional parameter.
bool parse(String text, [bool strict = false]) => text.isNotEmpty;

/// `label` -> UNUSED: the call inside passes a named argument of that name,
/// which doesn't read it.
void forward(int label) => _labeled(label: 1);

void _labeled({required int label}) => print(label);

/// `sample` -> UNUSED in a generic function.
void enroll<T>(String name, T sample) => print(name);

/// `index` -> UNUSED in an empty body.
void onTap(int index) {}

/// `unused` -> UNUSED: this doc comment's link to [docLinked] doesn't tear it
/// off.
void docLinked(int unused) => print('linked');

class Printer {
  /// `prefix` -> UNUSED, a named parameter of a method.
  void write(String text, {String prefix = ''}) => print(text);

  /// `count` -> UNUSED in a static method that a generic call uses.
  static List<T> repeat<T>(T value, int count) => [value];
}

class Account {
  /// `currency` -> UNUSED; `this.balance` and the initializer's `owner` are
  /// read.
  Account(this.balance, String owner, String currency) : name = owner;

  final int balance;
  final String name;
}

class Animal(final String name, {required final int legs});

/// `nickname` -> UNUSED in a primary constructor; `super.name` and
/// `super.legs` pass their values on, and `final int age` is a field.
class Dog(super.name, final int age, String nickname, {required super.legs})
    extends Animal;

extension Shouting on String {
  /// `times` -> UNUSED in an extension method.
  String shout(int times) => toUpperCase();
}

enum Level {
  low(1),
  high(2);

  /// `weight` -> UNUSED in the constructor of an enhanced enum.
  const Level(int weight);
}

// --- Not reported ---

/// Named `_`: unused on purpose.
void ignoreFirst(int _, int second) => print(second);

/// Torn off below, so a function type fixes its signature.
void onEach(int value) {}

/// Torn off with type arguments.
void onEachTyped<T>(T value) => print('typed');

/// `value` is read only by a closure: the closure's own `value` shadows it.
int shadowed(int value) => [1].map((value) => value + 1).length;

/// The closure's and the function type's parameters aren't this function's.
void apply(void Function(int item) callback) {
  print([1].map((unusedByClosure) => 0));
  callback(1);
}

class Greeter {
  /// A `call` method: an object passed as a function uses it too.
  void call(String name) => print('hello');
}

abstract class Shape {
  /// Abstract: no body reads its parameters.
  double area(double scale);

  /// Overridden below, so a subtype shares its signature.
  void draw(Object canvas) {}
}

class Square extends Shape {
  @override
  double area(double scale) => 1;

  @override
  void draw(Object canvas) => print(canvas);

  /// Torn off as `square.resize`.
  void resize(int factor) {}
}

class Base {
  Base(this.id);

  final int id;
}

class Derived extends Base {
  /// `super.id` passes the value on.
  Derived(super.id);

  /// A redirecting factory passes its parameters on.
  factory Derived.from(int id) = Derived;
}

/// Declaring parameters are fields; `step` is read by the field initializer.
class Range(final int start, int step) {
  final int end = start + step;
}

/// `lives` is read by the body of the primary constructor.
class Cat(super.name, int lives, {required super.legs}) extends Animal {
  this : assert(lives > 0);
}

/// The server's outline has no constructor for the primary constructor of an
/// enum, so `unchecked` isn't reported.
enum Coin(final int cents, int unchecked) {
  penny(1, 0),
}

/// External: no body here.
external void native(int handle);

class Thermostat {
  int _target = 20;

  int get target => _target;

  /// A setter needs exactly one parameter, so its `value` isn't reported.
  set target(int value) => _target = 20;
}

class Native {
  /// External constructors: no body and no initializers here.
  external factory Native(int code);

  external Native.named(int code);
}

abstract interface class Sink {
  void put(int value);
}

class ListSink implements Sink {
  /// Implements `Sink.put` without `@override`.
  // ignore: annotate_overrides
  void put(int value) {}
}

class _Writer {
  void _emit(int code) => print(code);
}

class _QuietWriter extends _Writer {
  /// Overrides `_Writer._emit` without `@override`.
  // ignore: annotate_overrides
  void _emit(int code) {}
}

mixin Loud {}

class Speaker {
  /// The mixin application class `LoudSpeaker` copies this constructor and
  /// passes `volume` on.
  Speaker(int volume);
}

class LoudSpeaker = Speaker with Loud;

/// Kept by a marker, with its parameters.
// ciach:ignore
void keptByMarker(int unused) => print('kept');

/// Unused itself: reported as a function, not for its parameter.
void deadFunction(int unused) {}

/// An entry point, so the runtime fixes its signature.
void main(List<String> args) => print('main');

// --- Uses ---

/// An entry point -> skipped; keeps the rest of the fixture live.
@pragma('vm:entry-point')
void useParameters() {
  log('a', 1);
  print(_sum(1, 2, 3));
  print(parse('a', true));
  forward(1);
  onTap(1);
  enroll('a', 1);
  Printer().write('a', prefix: '>');
  print(Printer.repeat<int>(1, 2));
  print(Account(1, 'a', 'PLN').name);
  ignoreFirst(1, 2);
  [1].forEach(onEach);
  [1].forEach(onEachTyped<int>);
  print(shadowed(1));
  apply(print);
  docLinked(1);
  final Shape square = Square()..draw(1);
  print(square.area(1));
  [1].forEach(Square().resize);
  print(Derived.from(1).id);
  print(Range(1, 2).end);
  print(Dog('Rex', 3, 'R', legs: 4).age);
  print(Cat('Tom', 9, legs: 4).legs);
  print(Coin.penny.cents);
  keptByMarker(1);
  native(1);
  print((Thermostat()..target = 1).target);
  print(Native.named(1));
  print(Native(1));
  final Sink sink = ListSink()..put(1);
  print(sink);
  final _Writer writer = _QuietWriter().._emit(1);
  print(writer);
  print(LoudSpeaker(1));
  print('a'.shout(2));
  print(Level.values);
  Greeter()('a');
}
