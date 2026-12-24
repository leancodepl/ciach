// Functions declared in the body of a member, which are not members of the
// type. Scanned by its own test.
// ignore_for_file: unused_element

/// `area` is called, and it calls its local function -> USED.
extension Measured on int {
  int area() {
    int square(int side) => side * side;
    return square(this);
  }
}

/// `label` is called -> USED; only its local function and `stale` are
/// reported.
extension Labeled on int {
  String label() {
    String unusedInLabel() => '';
    return '$this';
  }

  String stale() => '';
}

/// Unnamed, and `initials` is called -> USED; only its local function is
/// reported.
extension on String {
  String initials() {
    String unusedInInitials() => '';
    return this[0];
  }
}

/// Its one member is unused -> UNUSED (extension), reported without the
/// member and its local function.
extension Untouched on int {
  int untouched() {
    int nested() => 1;
    return nested();
  }
}

/// Used only in a `with` clause, but `sail` is called through `Boat` -> USED;
/// only its local function is reported.
mixin Sailing {
  int sail() {
    int unusedInSail() => 1;
    return 2;
  }
}

/// Used only in an `implements` clause, but `row` is called through `Boat` ->
/// USED; only its local function is reported.
class Rowing {
  int row() {
    int unusedInRow() => 1;
    return 2;
  }
}

abstract class Boat with Sailing implements Rowing {}

class Dinghy extends Boat {
  @override
  int row() => 3;
}

/// Used only in a `with` clause, and its one member is unused -> UNUSED
/// (class), reported without the member and its local function.
mixin Drifting {
  int drift() {
    int nested() => 1;
    return nested();
  }
}

class Raft with Drifting {}

/// Its values and `isPort` are used -> USED; only the local function is
/// reported.
enum Side {
  port,
  starboard;

  bool isPort() {
    bool unusedInIsPort() => true;
    return this == port;
  }
}

/// `doubled` is called -> USED; only its local function is reported.
extension type Knots(int value) {
  int doubled() {
    int unusedInDoubled() => 1;
    return value * 2;
  }
}

void useLocalFunctions(Boat boat) {
  print([1.area(), 1.label(), 'a'.initials(), boat.sail(), boat.row()]);
  print([Raft(), Side.starboard.isPort(), Knots(1).doubled()]);
}
