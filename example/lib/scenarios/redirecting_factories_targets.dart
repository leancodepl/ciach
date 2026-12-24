// The targets of the factories in redirecting_factories.dart. Each is USED
// because of its factory alone, unless its comment says otherwise.

// Some factories need a constructor parameter that nothing reads.
// ignore_for_file: avoid_unused_constructor_parameters

import 'package:sample_pkg/scenarios/redirecting_factories.dart';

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

/// Only the factory `RedirectingClass.dead` uses it -> UNUSED.
class DeadTarget implements RedirectingClass {
  DeadTarget();
}

extension type ExtensionTypeTarget(int value)
    implements RedirectingExtensionType {}
