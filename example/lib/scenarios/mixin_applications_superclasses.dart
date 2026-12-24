// Some subclasses pass a constructor parameter that nothing reads.
// ignore_for_file: avoid_unused_constructor_parameters

// The superclasses of the mixin application classes in
// mixin_applications_classes.dart. mixin_applications.dart uses each
// constructor through those classes alone, unless its comment says otherwise.

class CalledBase {
  CalledBase(int read) {
    print(read);
  }
}

class AliasedBase {
  AliasedBase(int read) {
    print(read);
  }
}

typedef AliasOfBase = AliasedBase;

class ChainedBase {
  ChainedBase(int read) {
    print(read);
  }
}

class SuperCallBase {
  SuperCallBase(int read) {
    print(read);
  }

  SuperCallBase.named();

  /// No subclass calls it -> UNUSED.
  SuperCallBase.uncalled();
}

class ImplicitSuperCallBase {
  ImplicitSuperCallBase() {
    print('called');
  }
}

class AliasedSuperCallBase {
  /// `unread` is never read, but a subclass of the mixin application class
  /// passes it.
  AliasedSuperCallBase.named(int unread) {
    print('called');
  }
}

typedef AliasOfSuperCallBase = AliasedSuperCallBase;

/// The `>=` isn't the `=` of a mixin application class.
class ComparingBase<T> {
  ComparingBase(int read) {
    print(read >= least);
  }

  int get least => 0;
}

class NamedCallBase {
  /// Only `NamedCallBase.named` is called -> UNUSED.
  NamedCallBase(int read) {
    print(read);
  }

  NamedCallBase.named();
}

class UncalledBase {
  /// Nothing uses `UncalledMixinApplication` -> UNUSED.
  UncalledBase(int read) {
    print(read);
  }

  static void run() {}
}
