/*
 * AI-Provenance:
 *   harness: Claude Code
 */

// Fields that code sets but never reads. They are report-only. Scanned only by
// test/finder/never_read_fields_test.dart.

import 'dart:ffi';

// --- Reported ---

/// `middleName` -> NEVER READ: only the constructor and `copyWith` use it.
/// `suffix` -> NEVER READ, with a conditional expression and `copyWith`.
class Person {
  const Person({required this.name, this.middleName, this.suffix = ''});

  final String name;
  final String? middleName;
  final String suffix;

  Person copyWith({String? name, String? middleName, String? suffix}) => Person(
    name: name ?? this.name,
    middleName: middleName ?? this.middleName,
    suffix: suffix == '' ? this.suffix : suffix ?? '',
  );
}

/// Every field but `total` -> NEVER READ: each is only set, in another way.
class Counter {
  Counter(int start) : initial = start, copied = start;

  Counter.from(Counter other) : initial = 0, copied = other.copied;

  final int initial;
  final int copied;
  int assigned = 0;
  int added = 0;
  int incremented = 0;
  int cascaded = 0;
  int self = 0;
  int total = 0;
  static int shared = 0;

  void update(Counter other) {
    assigned = 1;
    other.assigned = 3;
    added += 1;
    incremented++;
    ++other.incremented;
    other
      ..cascaded = 4
      ..total = 5;
    self = other.self;
    shared = 1;
  }
}

/// `kind` -> NEVER READ: a subclass passes it as `super.kind`.
class Shape {
  Shape({required this.kind});

  final String kind;
}

class Square extends Shape {
  Square({required super.kind});
}

/// `title` -> NEVER READ, a declaring parameter of a primary constructor.
class Page({final String title = ''});

/// `theme` -> NEVER READ, a declaring parameter of a class with a body, which
/// reads the other ones.
class Panel({
  required final int width,
  required final int height,
  required final int depth,
  final String theme = '',
}) {
  this : assert(width > 0) {
    print(height);
  }

  final int volume = depth * 2;

  Panel copyWith({String? theme}) => Panel(
    width: volume,
    height: volume,
    depth: volume,
    theme: theme ?? this.theme,
  );
}

/// `level` -> NEVER READ: only the local variable, the parameter and the
/// field of another class with this name are read.
class Message {
  Message(this.level);

  final int level;
}

class Log {
  Log(this.level);

  final int level;

  void write(int level) => print(level + this.level);
}

/// `linked` -> NEVER READ: [linked] in a doc comment is no read.
class Documented {
  Documented(this.linked);

  final int linked;
}

/// `retries` -> NEVER READ; its parameter, which no call passes, isn't
/// reported as well.
class Client {
  Client({this.retries = 3});

  final int retries;
}

// --- Read ---

/// Each field is read in another way.
class Readings {
  Readings({
    this.compared = 0,
    this.printed = 0,
    this.matched = 0,
    this.matchedByName = 0,
    this.positional = 0,
    this.renamed = 0,
    this.checked = 0,
    this.asserted = 0,
  }) : assert(asserted > 0);

  final int compared;
  final int printed;
  final int matched;
  final int matchedByName;
  final int positional;
  final int renamed;
  final int checked;
  final int asserted;
  int assignedAsValue = 0;
  int incrementedAsValue = 0;
  int returned = 0;
  int? defaulted;
  List<int> items = [];

  Readings swapped() => Readings(compared: renamed, checked: checked + 1);

  int next() => incrementedAsValue++;

  int set(int value) => returned = value;

  void update() {
    print(assignedAsValue = 1);
    defaulted ??= 1;
    items[0] = 1;
  }

  @override
  bool operator ==(Object other) =>
      other is Readings && compared == other.compared;

  @override
  int get hashCode => 0;

  @override
  String toString() => 'Readings($printed)';
}

int match(Object value) => switch (value) {
  Readings(:final matched, matchedByName: final other) => matched + other,
  _ => 0,
};

void take(int value) => print(value);

void takePositional(Readings readings) => take(readings.positional);

/// `inherited` is read in the subclass, and `initialized` by an initializer.
class Base {
  Base({required this.inherited, required this.initialized})
    : doubled = initialized * 2;

  final int inherited;
  final int initialized;
  final int doubled;
}

class Derived extends Base {
  Derived({required super.inherited}) : super(initialized: 1);

  int read() => super.inherited + doubled;
}

// --- Not reported: something that ciach can't see may read the field ---

/// A caller of `HasId.id` may get an `Entity`.
abstract interface class HasId {
  int get id;
}

class Entity implements HasId {
  Entity(this.id);

  @override
  final int id;
}

/// `serial` implements `HasSerial.serial` only in `Numbered`.
class Device {
  Device(this.serial);

  final int serial;
}

abstract interface class HasSerial {
  int get serial;
}

class Numbered extends Device implements HasSerial {
  Numbered(super.serial);
}

/// `nick` is read through `dynamic`.
class User {
  User(this.nick);

  final String nick;
}

// The use through `dynamic` is what this case covers.
// ignore: avoid_dynamic_calls
void printNick(dynamic user) => print(user.nick);

/// A code generator can read the fields of an annotation.
class Route {
  const Route(this.path);

  final String path;
}

class Inject {
  const Inject({this.scope = ''});

  final String scope;
}

const inject = Inject(scope: 'app');

@Route('/home')
@inject
class HomePage {}

/// Native code reads the fields of a struct.
final class Point extends Struct {
  @Int32()
  external int x;
}

void setPoint(Point point) => point.x = 1;

void movePoint(Point point) {
  point.x = 2;
}

/// The representation of an extension type.
extension type Id(int value) {}

class Kept {
  Kept(this.flag);

  // ciach:ignore
  final int flag;
}

/// `size` isn't reported as well as its class, which nothing uses.
class Unused {
  Unused(this.size);

  final int size;
}

void main() {
  const person = Person(name: 'a', middleName: 'b');
  print(person.copyWith(name: 'b', middleName: 'c', suffix: 'd').name);
  print(Counter(1).total);
  Counter.from(Counter(1)).update(Counter(2));
  Square(kind: 'square');
  Page(title: 'a');
  Panel(width: 1, height: 2, depth: 3, theme: 'a').copyWith(theme: 'b');
  Message(1);
  Log(1).write(2);
  Documented(1);
  Client();
  Readings()
    ..swapped()
    ..next()
    ..set(1)
    ..update();
  print(match(Readings()));
  takePositional(Readings());
  Derived(inherited: 1).read();
  print(Entity(1));
  Numbered(1);
  printNick(User('a'));
  HomePage();
  print([setPoint, movePoint]);
  print(Id(1));
  Kept(1);
}
