// Static members of a class and of its subclass that share a name. A static
// member overrides nothing, so removing the one in `StaticBase` must keep the
// one in `StaticSubclass`. Kept alive from bin/app.dart.

/// Used as the superclass of `StaticSubclass`. None of its members is used ->
/// each is UNUSED.
class StaticBase {
  static int field = 1;
  static const constant = 1;
  static int method() => 1;
  static int get getter => 1;
  static set setter(int value) {}
  static int unusedInBoth() => 1;
}

/// Used by `useStaticSubclass`, and so is each member -> USED, except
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
