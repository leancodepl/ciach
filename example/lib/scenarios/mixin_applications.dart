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

List<Object> useMixinApplications() => [
  CalledMixinApplication(1),
  GenericMixinApplication<({int field})>(1),
  OuterMixinApplication(1),
  SuperCallSubclass(1),
  NamedSuperCallSubclass(),
  AliasedSuperCallSubclass(1),
  ComparingMixinApplication(1),
  ImplicitSuperCallSubclass(),
  NamedCallMixinApplication<int>.named(),
  OuterNamedCallMixinApplication.named(),
];
