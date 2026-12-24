// Has a redirecting factory. The test of redirecting_factories.dart doesn't
// scan this file, but its uses count.

import 'package:sample_pkg/scenarios/redirecting_factories_targets.dart';

abstract class UnscannedRedirectingClass {
  factory UnscannedRedirectingClass() = TargetOfUnscannedFactory;
}
