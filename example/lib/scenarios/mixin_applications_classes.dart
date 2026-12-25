import 'package:sample_pkg/scenarios/mixin_applications_superclasses.dart';
import 'package:sample_pkg/scenarios/mixin_applications_superclasses.dart'
    as prefixed;

mixin AppliedMixin {}

class Pair {
  const Pair(this.first, this.second);

  final Object first;
  final Object second;
}

class CalledMixinApplication = prefixed.CalledBase with AppliedMixin;

class GenericMixinApplication<
  @Pair(1 == 2, {'>'}) T extends ({int field})
> = AliasOfBase
    with AppliedMixin;

class ChainedMixinApplication = ChainedBase with AppliedMixin;

class OuterMixinApplication = ChainedMixinApplication with AppliedMixin;

class SuperCallMixinApplication = SuperCallBase with AppliedMixin;

class ImplicitSuperCallMixinApplication = ImplicitSuperCallBase
    with AppliedMixin;

class AliasedSuperCallMixinApplication = AliasOfSuperCallBase with AppliedMixin;

class ComparingMixinApplication = ComparingBase<int> with AppliedMixin;

class NamedCallMixinApplication<T> = NamedCallBase with AppliedMixin;

class OuterNamedCallMixinApplication = NamedCallMixinApplication<int>
    with AppliedMixin;

/// Never used -> UNUSED.
class UncalledMixinApplication = UncalledBase with AppliedMixin;
