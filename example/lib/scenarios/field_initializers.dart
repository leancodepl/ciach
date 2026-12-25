/// Unread fields, whose initializers `--remove` deletes with them.
library;

// Each initializer is written the way that ciach has to recognize.
// ignore_for_file: prefer_collection_literals, prefer_const_constructors
// ignore_for_file: prefer_function_declarations_over_variables
// ignore_for_file: prefer_inlined_adds, type_annotate_public_apis

import 'dart:async';

import 'package:sample_pkg/scenarios/field_initializers_prefixed.dart'
    as prefixed;

enum Mode { light }

class Constant {
  const Constant();

  Constant next() => const Constant();
}

int counter = 0;

int count() => ++counter;

int get current => counter;

/// Unread fields whose initializers have no side effect.
class RemovedInitializers {
  int? none;
  final number = -1;
  final adjacentStrings =
      'a' // The first half.
      'b';
  final multiLineString = '''
a

b''';
  final nothing = null;
  final mode = Mode.light;
  final Mode shorthandMode = .light;
  final prefixedMode = prefixed.PrefixedMode.dark;
  final type = int;
  final genericType = Map<String, List<int>>;
  final constant = const Constant();
  final constantList = const [Constant()];
  final emptyList = <int>[];
  final Map<String, List<int>> emptyMap = {};
  final typeArguments =
      <List<prefixed.PrefixedMode?>, Future<void> Function(int, String?)>{};
  final nested = {
    'a': [1, const Constant()],
    'b': <Object?>[null, true, Mode.light],
  };
  final functionLiteral = (int x) => x;
  final asyncFunctionLiteral = () async {
    await Future<void>.value();
  };
  final function = print;
  final prefixedFunction = prefixed.prefixedFunction;
  final staticMethod = int.parse;
  final constructor = Constant.new;
  final record = (1, [Mode.light], print);
  final namedRecord = (1, name: 'a', constant: const Constant());
  final onlyNamedRecord = (name: 'a');
  final constantSet = const {Constant()};
  final constantAsMapValue = {1: const Constant()};
  final safeKeys = {1, 'a', Mode.light, Mode, print, (1, 'a')};
  late final lateCall = count();
  static final staticCall = count();
}

/// Unread fields whose initializers can have a side effect.
class KeptInitializers {
  final subscription = Stream.value(1).listen(print);
  final instance = Constant();
  final genericInstances = [Set<int>(), Set<int>];
  final Constant shorthandInstance = .new();
  final cascade = [1]..add(count());
  final variable = counter;
  final getter = current;
  final callInList = [1, count()];
  final spread = [...?null];
  final interpolation = '${count()}';
  final afterConstant = const Constant().next();
  final operator = 1 + 2;
  final calledLiteral = (() => 1)();
  final calledStaticMethod = int.parse('1');
  final callInRecord = (1, count());
  final instanceMethod = count().toString;
  final constantInSet = {const Constant()};
  final constantAsMapKey = {const Constant(): 1};
  final constantRecordInSet = {(const Constant(), 1)};
  final constantSetInList = [
    {const Constant()},
  ];
}

/// The initializers of a class with a `const` constructor are constant.
class ConstConstructor {
  const ConstConstructor();

  final sum = 1 + 2;
}

class NamedConstConstructor {
  const NamedConstConstructor.named();

  final sum = 1 + 2;
}

class const PrimaryConstConstructor() {
  final sum = 1 + 2;
}

class ConstFactory {
  ConstFactory();

  const factory ConstFactory.other() = ConstFactoryTarget;

  final sum = 1 + 2;
}

class ConstFactoryTarget implements ConstFactory {
  const ConstFactoryTarget();

  @override
  final sum = 1 + 2;
}

/// Shares statements between fields that go and fields that stay.
class SharedStatement {
  final first = 1, called = count(), last = 2;
}

/// Its fields get their values from the constructor.
class ConstructorValues {
  ConstructorValues() : fromList = count() {
    inBody = count();
  }

  final int fromList;
  int? inBody;
}

mixin MixinFields {
  final mixinNumber = 1;
  final mixinCall = count();
}

class WithMixin with MixinFields {}

enum EnumFields {
  value;

  final enumNumber = 1;
  final enumSum = 1 + 2;
}

class Declared {
  int get overriddenByCall => 1;
  int get overriddenByNumber => 1;
}

/// An unused class goes with its fields, and doesn't keep `x`.
class OverriddenInUnused {
  int get x => 1;
}

class UnusedOverriding implements OverriddenInUnused {
  @override
  final x = count();
}

class Overriding implements Declared {
  @override
  final overriddenByCall = count();
  @override
  final overriddenByNumber = 1;
}

/// Unused as a whole.
class UnusedWithCall {
  final timer = Timer(Duration.zero, () {});
}

void main() => print([
  RemovedInitializers(),
  KeptInitializers(),
  ConstConstructor(),
  NamedConstConstructor.named(),
  PrimaryConstConstructor(),
  ConstFactory(),
  ConstFactory.other(),
  SharedStatement(),
  OverriddenInUnused(),
  ConstructorValues(),
  WithMixin(),
  EnumFields.value,
  Overriding() as Declared,
]);
