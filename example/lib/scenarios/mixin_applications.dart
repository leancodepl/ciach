// Uses constructors through mixin application classes. The analysis server
// reports such a use only in a file that has the name of the superclass or the
// word `new` in its code, so this file has neither.

import 'package:sample_pkg/scenarios/mixin_applications_classes.dart';

typedef SuperCallAlias = SuperCallMixinApplication;

class SuperCallSubclass extends SuperCallMixinApplication {
  SuperCallSubclass(super.read);
}

class NamedSuperCallSubclass extends SuperCallAlias {
  NamedSuperCallSubclass() : super.named();
}

class AliasedSuperCallSubclass extends AliasedSuperCallMixinApplication {
  AliasedSuperCallSubclass(super.passed) : super.named();
}

class ImplicitSuperCallSubclass extends ImplicitSuperCallMixinApplication {}

class UncalledSubclass extends SuperCallMixinApplication {
  /// Nothing calls it -> UNUSED, but without it, the class doesn't compile,
  /// because the superclass needs an argument.
  UncalledSubclass() : super(1);
}

List<Object> useMixinApplications() => [
  CalledMixinApplication(1),
  GenericMixinApplication<({int field})>(1),
  OuterMixinApplication(1),
  SuperCallSubclass(1),
  NamedSuperCallSubclass(),
  AliasedSuperCallSubclass(1),
  ComparingMixinApplication(1),
  ImplicitSuperCallSubclass(),
  NamedCallMixinApplication<List<(int, {int b})>>.named(),
  OuterNamedCallMixinApplication.named(),
  (Object object) => object is UncalledSubclass,
];
