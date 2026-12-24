// Redirecting factories to classes that this file names nowhere else. The
// analysis server doesn't report such a use, so ciach has to find it. Every
// factory but `RedirectingClass.dead` is called from bin/app.dart.

import 'package:sample_pkg/scenarios/redirecting_factories_prefixed.dart'
    as prefixed;
import 'package:sample_pkg/scenarios/redirecting_factories_targets.dart';

abstract class RedirectingClass {
  factory RedirectingClass.unnamed(int read, int unread) = UnnamedTarget;
  factory RedirectingClass.implicit() = ImplicitTarget;
  factory RedirectingClass.named() = NamedTarget.named;
  factory RedirectingClass.prefixed() = prefixed.PrefixedTarget.named;
  factory RedirectingClass.generic() = GenericTarget<int>;
  factory RedirectingClass.alias() = TargetAlias;
  factory RedirectingClass.implemented() = ImplementedTarget;

  /// Never called -> UNUSED, and with it `DeadTarget`.
  factory RedirectingClass.dead() = DeadTarget;
}

extension type RedirectingExtensionType(int value) {
  factory RedirectingExtensionType.other(int value) = ExtensionTypeTarget;
}
