// The superclasses of the classes in primary_constructors_subclasses.dart,
// whose primary constructors alone use each constructor here, unless its comment
// says otherwise. The analysis server doesn't report a use by a primary
// constructor without `super(…)`.

class ImplicitCallBase {
  ImplicitCallBase() {
    print('called');
  }

  /// Nothing calls it -> UNUSED.
  ImplicitCallBase.uncalled();
}

class BodyPartBase {
  BodyPartBase() {
    print('called');
  }
}

class ExplicitCallBase {
  ExplicitCallBase() {
    print('called');
  }
}

class NamedSubclassConstructorBase {
  NamedSubclassConstructorBase() {
    print('called');
  }
}

class ConstBase {
  const ConstBase();

  const ConstBase.named();
}

class PositionalParameterBase {
  PositionalParameterBase(int read) {
    print(read);
  }
}

class NamedParameterBase {
  NamedParameterBase({required int read}) {
    print(read);
  }
}

/// Every call passes `passed`, and only through `super.passed`.
class OptionalParameterBase {
  OptionalParameterBase({int passed = 0}) {
    print(passed);
  }
}

class GenericBase<T> {
  GenericBase(T read) {
    print(read);
  }
}

class PrefixedBase {
  PrefixedBase() {
    print('called');
  }
}

class AliasedBase<T> {
  AliasedBase() {
    print('called');
  }
}

typedef AliasOfBase = AliasedBase<int>;

class WithClauseBase {
  WithClauseBase() {
    print('called');
  }
}

class ImplementsClauseBase {
  ImplementsClauseBase() {
    print('called');
  }
}

class MixinApplicationBase {
  MixinApplicationBase() {
    print('called');
  }
}

mixin ClauseMixin {
  int get mixedIn => 1;
}

abstract interface class ClauseInterface {}

class MixinApplication = MixinApplicationBase with ClauseMixin;

class NamedSuperCallBase {
  /// The only subclass calls `super.named()` -> UNUSED.
  NamedSuperCallBase() {
    print('uncalled');
  }

  NamedSuperCallBase.named();
}

class DeadSubclassBase {
  /// Only the constructor of a dead class calls it -> UNUSED when transitive.
  DeadSubclassBase() {
    print('uncalled');
  }

  static void run() {}
}
