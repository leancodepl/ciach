import 'package:sample_pkg/scenarios/redirecting_factories.dart';

/// `RedirectingClass.prefixed` names it with an import prefix -> USED.
class PrefixedTarget implements RedirectingClass {
  PrefixedTarget.named();
}
