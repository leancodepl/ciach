// The targets of the factories in redirecting_factories.dart. Each is USED
// because of its factory alone, unless its comment says otherwise.

// Some factories need a constructor parameter that nothing reads.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:sample_pkg/scenarios/redirecting_factories.dart';
import 'package:sample_pkg/scenarios/unscanned_redirecting_factory.dart';

/// `unread` is never read, but the factory needs the constructor to have it.
class UnnamedTarget implements RedirectingClass {
  UnnamedTarget(int read, int unread) {
    print(read);
  }
}

class ImplicitTarget implements RedirectingClass {}

class NamedTarget implements RedirectingClass {
  NamedTarget.named();

  /// Never called -> UNUSED.
  NamedTarget.unused();
}

class GenericTarget<T> implements RedirectingClass {
  GenericTarget();
}

class AliasedTarget implements RedirectingClass {
  AliasedTarget();
}

/// `RedirectingClass.alias` names it -> USED.
typedef TargetAlias = AliasedTarget;

/// An `implements` clause names it too, but `--remove` can't delete it from
/// that clause, because the factory still uses it.
class ImplementedTarget implements RedirectingClass {}

/// Constructed in bin/app.dart -> USED.
class ImplementingClass implements ImplementedTarget {}

class PrimaryTarget.named(int read) implements RedirectingClass;

/// The factory `RedirectingClass.mixedIn` uses `named` through
/// `MixedInTarget` -> USED.
class MixedInBase {
  MixedInBase.named();

  /// Never called -> UNUSED.
  MixedInBase.other();
}

mixin EmptyMixin {}

typedef MixedInAlias = MixedInBase;

class MixedInMiddle = MixedInAlias with EmptyMixin;

class MixedInTarget<T extends ({int field})> = MixedInMiddle
    with EmptyMixin
    implements RedirectingClass;

/// The factory `RedirectingClass.mixedInUnnamed` uses the constructor through
/// `MixedInUnnamedTarget` -> USED.
class MixedInUnnamedBase {
  MixedInUnnamedBase(int read) {
    print(read);
  }
}

class MixedInUnnamedTarget = MixedInUnnamedBase
    with EmptyMixin
    implements RedirectingClass;

class CommentedTarget implements RedirectingClass {}

class SameNameTarget implements RedirectingClass {}

/// The factory in unscanned_redirecting_factory.dart names it -> USED.
class TargetOfUnscannedFactory implements UnscannedRedirectingClass {}

/// Only the factory `RedirectingClass.dead` uses it -> UNUSED.
class DeadTarget implements RedirectingClass {
  DeadTarget();
}

extension type ExtensionTypeTarget(int value)
    implements RedirectingExtensionType {}
