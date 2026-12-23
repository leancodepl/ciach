// Fixtures for the remove-safety guards. Flutter-free and self-contained: each
// class/enum is kept *alive* only by a type reference (never constructed), so
// its constructor / values are dead while the type itself stays. Scanned only
// by the dedicated guard tests (excluded from the default-run assertions); see
// test/finder_test.dart.

// --- Guard 2: emptying a still-referenced enum ---
//
// This is the non-`.values` path: no value is named individually and `.values`
// is never iterated, so every value is dead while the enum TYPE stays
// referenced. Enums that *are* `.values`-iterated count as used and are never
// reported instead (see scenarios/enum_values.dart).

/// Neither value is referenced, but the enum TYPE is (as a parameter type
/// below), so removing both would leave `enum EmptyableStatus {}` — a compile
/// error. So the enum is reported once instead of its values, and it is
/// report-only (removalBlocked).
enum EmptyableStatus { pending, settled }

/// Uses the enum TYPE (keeping it alive) without naming either value.
String describeStatus(EmptyableStatus status) => status.name;

// --- Guard 3: sole constructor with final fields ---

/// A live class (referenced as a type below) whose SOLE constructor is never
/// invoked. It has a `final` instance field, so auto-removing the constructor
/// would strand `final label` (`final_not_initialized`) — the constructor
/// finding must be report-only.
class LabeledBox {
  const LabeledBox(this.label);

  final String label;
}

/// References [LabeledBox] as a TYPE only (never constructs it), keeping the
/// class alive while its constructor is dead.
void useLabeledBoxType(LabeledBox? box) => print(box);

// --- Guard 4: super-forwarding constructor ---

/// A base class with NO zero-arg unnamed constructor: its only constructor
/// requires an argument.
class RequiresArg {
  RequiresArg(this.value);

  final int value;
}

/// A live subclass whose SOLE constructor forwards to the argument-taking super
/// constructor. Removing it would synthesize an implicit `ForwardingChild()`
/// calling `super()`, but [RequiresArg] has no zero-arg unnamed constructor
/// (`no_default_super_constructor`) — the finding must be report-only. The
/// subclass has no `final` field of its own, isolating guard 4 from guard 3.
class ForwardingChild extends RequiresArg {
  ForwardingChild(super.value);
}

/// References [ForwardingChild] as a TYPE only, keeping it alive while its
/// constructor is dead.
void useForwardingChildType(ForwardingChild? child) => print(child);

// --- Control: a safe sole-constructor removal (NOT blocked) ---

/// A live class whose sole constructor is dead but SAFE to remove: no `final`
/// fields and no super-constructor forwarding, so removing it just yields the
/// equivalent implicit default constructor. Its constructor is reported but
/// NOT blocked.
class MutableBag {
  MutableBag();

  int count = 0;
}

/// References [MutableBag] as a TYPE only, keeping it alive while its
/// constructor is dead.
void useMutableBagType(MutableBag? bag) => print(bag);

// --- Guard 4, by the shape of the superclass's constructors ---
//
// Each subclass below is kept alive by a type reference, and its sole
// constructor is dead. Whether removing it is safe depends on the implicit
// `super()` call that the implicit default constructor makes:
// - It compiles for a superclass without a constructor and for one whose
//   unnamed constructor has only optional named parameters.
// - It fails for a superclass with only a named constructor and for one whose
//   unnamed constructor has a `required` named parameter.

/// A superclass without a constructor of its own.
class ConstructorlessBase {}

/// Its constructor can be removed: `ConstructorlessBase()` takes no arguments.
class ChildOfConstructorlessBase extends ConstructorlessBase {
  ChildOfConstructorlessBase();
}

void useChildOfConstructorlessBase(ChildOfConstructorlessBase? child) =>
    print(child);

/// A superclass whose only constructor is named.
class NamedConstructorBase {
  NamedConstructorBase.create();
}

/// Its constructor is removal-blocked: `NamedConstructorBase` has no unnamed
/// constructor for `super()` to call.
class ChildOfNamedConstructorBase extends NamedConstructorBase {
  ChildOfNamedConstructorBase() : super.create();
}

void useChildOfNamedConstructorBase(ChildOfNamedConstructorBase? child) =>
    print(child);

/// A superclass whose unnamed constructor has a `required` named parameter.
class RequiredNamedBase {
  RequiredNamedBase({required this.size});

  final int size;
}

/// Its constructor is removal-blocked: `super()` misses `size`.
class ChildOfRequiredNamedBase extends RequiredNamedBase {
  ChildOfRequiredNamedBase({required super.size});
}

void useChildOfRequiredNamedBase(ChildOfRequiredNamedBase? child) =>
    print(child);

/// A superclass whose unnamed constructor has only an optional named
/// parameter, which is called `required`.
class OptionalNamedBase {
  OptionalNamedBase({this.required = false});

  final bool required;
}

/// Its constructor can be removed: `super()` compiles, because `required` here
/// names a parameter, not the keyword.
class ChildOfOptionalNamedBase extends OptionalNamedBase {
  ChildOfOptionalNamedBase({super.required});
}

void useChildOfOptionalNamedBase(ChildOfOptionalNamedBase? child) =>
    print(child);
