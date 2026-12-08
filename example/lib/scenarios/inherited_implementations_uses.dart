// Uses for scenarios/inherited_implementations.dart: each member that a class
// inherits as the implementation of an interface member is used here only
// through the interface.

import 'package:sample_pkg/scenarios/inherited_implementations.dart';

void useCalledInterface(CalledInterface called) {
  called.method();
  print(called.getter);
  called.setter = 1;
  print(called.field);
  print(called + called);
  called.viaMixin();
  callPrivate(called);
}

void readScope(ScopedInterface scoped) => print(scoped.scope);

void readFormat(FormatException exception) => print(exception.message);

void readFailure(FailureInterface failure) => print(failure.message);

void main() {
  useCalledInterface(InheritingClass());
  print([ImplementingSuperclass(), ImplementingMixin]);
  print([UnrelatedSubclass(), UnrelatedMixin]);
  readScope(ScopedNode());
  print(UnscopedNode());
  readFormat(SpanFormatException('format'));
  print(UnrelatedException());
  readFailure(RemoteFailure('failure'));
  print(UnrelatedRemoteException('remote'));
}
