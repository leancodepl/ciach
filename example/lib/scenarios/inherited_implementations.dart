// Members that a class inherits from a superclass or a mixin as the
// implementation of an interface member. inherited_implementations_uses.dart
// uses each of them only through the interface, so each is kept. Each kind
// has a member of the same name in an unrelated class, which nothing uses and
// which is reported, except the field that an initializing formal sets: the
// initializing formal counts as a use of it. Scanned by its own test.

/// The interface that inherited_implementations_uses.dart calls.
abstract class CalledInterface {
  void method();
  int get getter;
  set setter(int value);
  int get field;
  void _private();
  void viaMixin();
  CalledInterface operator +(CalledInterface other);
}

/// Doesn't implement `CalledInterface`, but its members implement those of
/// `CalledInterface` in `InheritingClass` -> each member USED.
class ImplementingSuperclass {
  void method() {}
  int get getter => 0;
  set setter(int value) {}
  final int field = 0;
  void _private() {}
  CalledInterface operator +(CalledInterface other) => other;
}

/// Its method implements `CalledInterface.viaMixin` in `InheritingClass`
/// -> USED.
mixin ImplementingMixin {
  void viaMixin() {}
}

class InheritingClass extends ImplementingSuperclass
    with ImplementingMixin
    implements CalledInterface {}

/// Calls `CalledInterface._private`, which only this library can name.
void callPrivate(CalledInterface called) => called._private();

/// Has a subclass, and its members are named like those of
/// `CalledInterface`, but nothing uses them -> each member UNUSED.
class UnrelatedSuperclass {
  void method() {}
  int get getter => 0;
  set setter(int value) {}
  final int field = 0;
  void _private() {}
  UnrelatedSuperclass operator +(UnrelatedSuperclass other) => other;
}

/// Its method is named like `CalledInterface.viaMixin` -> UNUSED.
mixin UnrelatedMixin {
  void viaMixin() {}
}

class UnrelatedSubclass extends UnrelatedSuperclass with UnrelatedMixin {}

/// The interface of a getter that a mixin implements.
abstract class ClauseOnlyInterface {
  String get scope;
}

/// Only a `with` clause names it, and its getter implements
/// `ClauseOnlyInterface.scope` in `ClauseOnlySubclass` -> USED.
mixin ClauseOnlyMixin {
  String get scope => 'scope';
}

class ClauseOnlySubclass with ClauseOnlyMixin implements ClauseOnlyInterface {}

/// Only a `with` clause names it, and nothing uses its getter -> UNUSED, as
/// a mixin that only clauses use.
mixin UnrelatedClauseOnlyMixin {
  String get scope => 'scope';
}

class UnrelatedClauseOnlySubclass with UnrelatedClauseOnlyMixin {}

/// Its getter implements `FormatException.message`, an interface member that
/// the SDK declares, in `SdkInterfaceSubclass` -> USED.
class SdkInterfaceSuperclass implements Exception {
  SdkInterfaceSuperclass(this._message);

  final String _message;

  String get message => _message;
}

class SdkInterfaceSubclass extends SdkInterfaceSuperclass
    implements FormatException {
  SdkInterfaceSubclass(super.message);

  @override
  Object? get source => null;

  @override
  int? get offset => null;
}

/// Its getter is named like `FormatException.message` -> UNUSED.
class UnrelatedSdkNamesakeClass implements Exception {
  String get message => 'message';
}

/// The interface of a field that an initializing formal sets.
abstract class InitializingFormalInterface {
  String get message;
}

/// Its field implements `InitializingFormalInterface.message` in
/// `InitializingFormalSubclass` -> USED.
class InitializingFormalSuperclass implements Exception {
  InitializingFormalSuperclass(this.message);

  final String message;
}

class InitializingFormalSubclass extends InitializingFormalSuperclass
    implements InitializingFormalInterface {
  InitializingFormalSubclass(super.message);
}

/// Nothing reads its field, but the initializing formal `this.message`
/// counts as a use of it -> USED.
class UnrelatedInitializingFormalClass implements Exception {
  UnrelatedInitializingFormalClass(this.message);

  final String message;
}
