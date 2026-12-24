// Static members of a class and of its subclass that share a name. A static
// member overrides nothing, so removing the one in `StaticBase` must keep the
// one in `StaticSubclass`. Kept alive from bin/app.dart.

/// The superclass of `StaticSubclass` -> USED. Nothing uses its members -> each
/// is UNUSED.
class StaticBase {
  static int field = 1;
  static const constant = 1;
  static int method() => 1;
  static int get getter => 1;
  static set setter(int value) {}
  static int unusedInBoth() => 1;
}

/// `useStaticSubclass` uses each member but `unusedInBoth` -> USED.
/// `unusedInBoth` -> UNUSED, with a finding of its own.
class StaticSubclass extends StaticBase {
  static int field = 2;
  static const constant = 2;
  static int method() => 2;
  static int get getter => 2;
  static set setter(int value) {}
  static int unusedInBoth() => 2;
}

/// Called from bin/app.dart -> USED.
int useStaticSubclass() {
  StaticSubclass.setter = StaticSubclass.field;
  return StaticSubclass.constant +
      StaticSubclass.method() +
      StaticSubclass.getter;
}
