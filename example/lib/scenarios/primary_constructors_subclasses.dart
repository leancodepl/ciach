// Calls the constructors in primary_constructors_superclasses.dart from primary
// constructors.

import 'package:sample_pkg/scenarios/primary_constructors_superclasses.dart';
import 'package:sample_pkg/scenarios/primary_constructors_superclasses.dart'
    as prefixed;

class SameFileBase {
  SameFileBase() {
    print('called');
  }
}

class SameFileSubclass() extends SameFileBase;

class ImplicitCall() extends ImplicitCallBase;

class BodyPart(int x) extends BodyPartBase {
  this : assert(x > 0);
}

class ExplicitCall() extends ExplicitCallBase {
  this : super();
}

class NamedSubclassConstructor.named() extends NamedSubclassConstructorBase;

class const ConstSubclass() extends ConstBase;

class PositionalParameter(super.read) extends PositionalParameterBase;

class NamedParameter({required super.read}) extends NamedParameterBase;

class OptionalParameter({super.passed}) extends OptionalParameterBase;

class Generic<T>(super.read) extends GenericBase<List<T>>;

class Prefixed() extends prefixed.PrefixedBase;

class Aliased() extends AliasOfBase;

class WithClause() extends WithClauseBase with ClauseMixin;

class ImplementsClause()
    extends ImplementsClauseBase
    implements ClauseInterface;

class MixinApplicationSubclass() extends MixinApplication;

class NamedSuperCall() extends NamedSuperCallBase {
  this : super.named();
}

/// Never used -> UNUSED.
class DeadSubclass() extends DeadSubclassBase;

/// Nothing in the scan calls it -> UNUSED.
void usePrimaryConstructorSubclasses() {
  DeadSubclassBase.run();
  print(const ConstBase.named());
  print(<ClauseInterface>[ImplementsClause()]);
  print(WithClause().mixedIn);
  print([
    SameFileSubclass(),
    ImplicitCall(),
    BodyPart(1),
    ExplicitCall(),
    NamedSubclassConstructor.named(),
    const ConstSubclass(),
    PositionalParameter(1),
    NamedParameter(read: 1),
    OptionalParameter(passed: 1),
    Generic<int>([1]),
    Prefixed(),
    Aliased(),
    MixinApplicationSubclass(),
    NamedSuperCall(),
  ]);
}
