// Fixtures for `call` methods, which an object invoked like a function
// (`obj(1)`) or used where a function is expected (`int Function(int) f = obj`)
// uses without a reference that the server reports. Every form of use is in
// call_methods_uses.dart. Scanned only by the dedicated test (excluded from
// the default-run assertions); see test/finder/call_methods_test.dart.
// Expected findings:
// - NeverCalled.call
// - OnlyCalledFromDeadCode.call
// - callFromDeadCode
// - UnusedStaticCall.call
// - NeverCalledBase.call

class Invoked {
  int call(int x) => x;
}

class TornOff {
  int call(int x) => x;
}

class TornOffAsFunction {
  int call(int x) => x;
}

class Generic {
  T call<T>(T x) => x;
}

class HeldInField {
  int call() => 1;
}

class Holder {
  final held = HeldInField();
}

class Base {
  int call() => 1;
}

class Derived extends Base {}

abstract interface class Handler {
  void call();
}

class HandlerImpl implements Handler {
  @override
  void call() {}
}

class Explicit {
  int call() => 1;
}

class ExplicitTearOff {
  int call() => 1;
}

/// Invoked only in an argument of an explicit `.call(…)`.
class InExplicitArgument {
  int call() => 1;
}

class ExplicitWithArgument {
  int call(int x) => x;
}

class Wrapped {
  const Wrapped();
}

extension WrappedCall on Wrapped {
  int call() => 1;
}

/// Invoked only through `this(…)`, from a method of its own class.
class SelfInvoked {
  int call(int x) => x;

  int twice(int x) => this(x) * 2;
}

class NeverCalled {
  int call() => 1;
}

class OnlyCalledFromDeadCode {
  int call() => 1;
}

int callFromDeadCode(OnlyCalledFromDeadCode callable) => callable();

enum Level {
  low;

  int call() => index;
}

mixin Callable {
  int call() => 1;
}

class WithCallable with Callable {}

class NamedParameter {
  int call({required int x}) => x;
}

/// An object can't invoke a static `call`, so only `StaticCall.call()` uses
/// it.
class StaticCall {
  static int call() => 1;
}

class UnusedStaticCall {
  static int call() => 1;
}

/// Torn off from a conditional expression and a `??` expression, whose
/// static type is this class.
class InComposite {
  int call(int x) => x;
}

abstract class InvokedThroughOverride<T> {
  T call(T x);
}

class InvokedOverride extends InvokedThroughOverride<int> {
  @override
  int call(int x) => x;
}

abstract interface class TornOffThroughOverride {
  int call(int x);
}

mixin TornOffMixin implements TornOffThroughOverride {
  @override
  int call(int x) => x;
}

class TornOffMiddle with TornOffMixin {
  @override
  int call(int x) => x + 1;
}

class TornOffOverride extends TornOffMiddle {
  @override
  int call(int x) => x + 2;
}

abstract class WithoutAnnotation {
  int call(int x);
}

class OverrideWithoutAnnotation extends WithoutAnnotation {
  // The missing `@override` is the case.
  // ignore: annotate_overrides
  int call(int x) => x;
}

abstract class InterfaceOfBoth {
  int call();
}

class SuperclassOfBoth {
  int call() => 1;
}

/// Its `call` is the one of [SuperclassOfBoth], and implements the one of
/// [InterfaceOfBoth].
class Both extends SuperclassOfBoth implements InterfaceOfBoth {}

abstract class NeverCalledBase {
  int call();
}

class NeverCalledOverride extends NeverCalledBase {
  @override
  int call() => 1;
}

/// Invoked on the result of another object, as in `CallReturningCallable()(1)`.
class CallReturningCallable {
  ReturnedCallable call(int x) => ReturnedCallable();
}

class ReturnedCallable {
  int call(int x) => x;
}

/// Invoked through a variable that takes its type from another invocation.
class CallReturningInferred {
  InferredCallable call(int x) => InferredCallable();
}

class InferredCallable {
  int call(int x) => x;
}

/// Invoked in a cascade.
class InCascade {
  void call(int x) {}
}

/// Invoked in a cascade, with type arguments.
class GenericInCascade {
  void call<T>(T x) {}
}

class CascadeHolder {
  final held = InCascade();
  final generic = GenericInCascade();
}
