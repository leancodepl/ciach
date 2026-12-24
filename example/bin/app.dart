import 'package:sample_pkg/callables.dart';
import 'package:sample_pkg/extensions.dart';
import 'package:sample_pkg/greeting.dart';
import 'package:sample_pkg/orphans.dart';
import 'package:sample_pkg/private_ctors.dart';
import 'package:sample_pkg/scenarios/doc_only_types.dart';
import 'package:sample_pkg/scenarios/freezed_unions.dart';
import 'package:sample_pkg/scenarios/local_functions.dart';
import 'package:sample_pkg/scenarios/mixin_applications.dart';
import 'package:sample_pkg/scenarios/mixin_applications_superclasses.dart';
import 'package:sample_pkg/scenarios/overrides.dart';
import 'package:sample_pkg/scenarios/overrides_impl.dart';
import 'package:sample_pkg/scenarios/overrides_static.dart';
import 'package:sample_pkg/scenarios/redirecting_factories.dart';
import 'package:sample_pkg/scenarios/redirecting_factories_targets.dart';
import 'package:sample_pkg/scenarios/self_references.dart';
import 'package:sample_pkg/scenarios/serialization.dart';
import 'package:sample_pkg/scenarios/transitive.dart';
import 'package:sample_pkg/scenarios/transitive_kept_constructors.dart';
import 'package:sample_pkg/scenarios/unions.dart';
import 'package:sample_pkg/scenarios/widgets.dart';
import 'package:sample_pkg/scenarios/xref_dead_cycles.dart';
import 'package:sample_pkg/scenarios/xref_shapes.dart';
import 'package:sample_pkg/shapes.dart';
import 'package:sample_pkg/user.dart';

void main() {
  final user = UsedClass('root');
  user.greet();
  user.nickname = 'Rooty';
  print(user.nickname);
  registerHandlers();
  print(usedConstant);
  print(factorial(5));
  print(Walker().walk(3));
  linksDocOnlyTypes();
  visitCount += 1;

  // Dog is instantiated (so both classes are used), but sound() is never
  // called. Animal.sound is therefore genuinely unused, and Dog.sound is only
  // reported when overrides are included (--also overrides).
  final Animal animal = Dog();
  print(animal);
  (animal as Dog).pace(Direction.north);

  print(5.doubled());

  final sum = const Vector2(1, 2) + const Vector2(3, 4);
  print(sum.x + sum.y);

  // Constructs LiveWidget -> a real, external use, so it is never flagged.
  print(const LiveWidget());
  print(keyedWidgetKey);

  // Keeps the override-scenario types alive, so only their members are dead:
  // `start()` is called through Pump, `prime()` never is, `drip()` only
  // through Tap, and `Mixed.live` is read while `Mixed.dead` is not.
  final Pump pump = Turbine();
  pump.start();
  Tap().drip();
  print([Dial(), Spigot(), const Meter(1), Pair()]);
  print(Mixed().live);
  print(useStaticSubclass());
  print(useMixinApplications());
  UncalledBase.run();

  // Calls every redirecting factory except `RedirectingClass.dead`.
  print([
    RedirectingClass.unnamed(1, 2),
    RedirectingClass.implicit(),
    RedirectingClass.named(),
    RedirectingClass.prefixed(),
    RedirectingClass.generic(),
    RedirectingClass.alias(),
    RedirectingClass.implemented(),
    RedirectingClass.commented(),
    RedirectingClass.mixedIn(),
    RedirectingClass.mixedInUnnamed(1),
    RedirectingClass.primary(1),
    RedirectingClass.sameNameAlias(),
    ImplementingClass(),
    RedirectingExtensionType.other(1),
  ]);

  // References ReferencedAsTypeOnly as a *type* only (never constructs it), so
  // the class stays USED while its constructor is reported unused.
  const ReferencedAsTypeOnly? typed = null;
  print(typed);

  // Constructs LiveSignal -> a real, non-pattern use, so it is never flagged as
  // a dead union member even under --also union-members. Also exercises the
  // three pattern-matching sites over Signal.
  final Signal signal = LiveSignal();
  print(describeStatement(signal));
  print(describeExpression(signal));
  print(isIfCaseSignal(signal));

  // Invokes `Multiplier.call` by invoking the object, which the reference
  // search doesn't report, so ciach finds this use another way.
  const multiplier = Multiplier(2);
  print(multiplier(21));

  // Private-constructor fixtures: each class is kept alive by a static
  // reference, but its private constructor is dead code and reported normally.
  // The sole zero-parameter `SoleMarker._()` additionally carries a
  // prevent-instantiation hint.
  print(SoleMarker.tag);
  print(MultiCtor.describe());
  print(ParamCtor.tag);

  // Uses `Base.fromJson` and keeps `Plain` alive, without calling any arm.
  print(decodeBase(const {'type': 'contestEvent', 'score': 1}));
  print(keepPlainAlive());

  // Keeps the serialization types alive without calling their fromJson/toJson.
  print(buildSerializable());

  // The live anchor of the local functions scenario.
  useLocalFunctions(Dinghy());

  // Live anchors of the transitive scenario.
  transitiveAnchor();
  print(liveReady(XrefLoadedState(active: true)));
  print(Odometer().live());
  const Lone? lone = null;
  print(lone?.arg);
  const Token? token = null;
  print(token?.value);

  // Keeps `KeptConstructor` alive without calling its constructor.
  const KeptConstructor? kept = null;
  print(kept?.code);
  print(PartlyUsedEnum.used);
}
