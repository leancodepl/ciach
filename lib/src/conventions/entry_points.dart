import 'package:ciach/src/conventions/resolved_declaration.dart';
import 'package:ciach/src/conventions/test_reflective_loader.dart';
import 'package:ciach/src/lsp/semantic_tokens.dart';
import 'package:ciach/src/source/symbols.dart';
import 'package:ciach/src/util/parsers.dart';
import 'package:collection/collection.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:petitparser/petitparser.dart';
import 'package:pro_lsp/pro_lsp.dart' show DocumentSymbol;

part 'annotation_named_entry_point.dart';
part 'named_entry_point.dart';
part 'pigeon_input_entry_point.dart';
part 'struct_fields_entry_point.dart';
part 'subtype_entry_point.dart';

/// A declaration a framework or tool calls by convention, with no source
/// reference for the search to find.
///
/// A rule selects declarations by their name, by an annotation, by a
/// supertype, or, in a Pigeon input file, by their kind and keywords, in the
/// files it lives in. It keeps what it selects, and for a type, it may keep
/// some of the type's members too. That is the whole contract the callers
/// apply themselves — flutter_tools finds `flutter_test_config.dart` by name
/// and generates a call to `testExecutable` — so a rule that selects by name
/// says nothing about the declaration's shape. The compiler enforces the
/// shape at the generated call site.
sealed class EntryPoint {
  /// Creates a rule that selects the declaration called [name], which is
  /// `name` or `Container.member`. [files] are POSIX globs relative to the
  /// package root, any of which may match (none means any file).
  ///
  /// A glob that does not parse throws the glob package's [FormatException],
  /// whose `source` is the glob.
  factory EntryPoint({
    required String name,
    required String reason,
    List<String> files,
  }) = NamedEntryPoint;

  EntryPoint._({required List<String> files})
    : _globs = [for (final file in files) .new(file, context: _posix)];

  /// Creates a rule that selects every class that has [supertype], from
  /// [package] or from any package when it is `null`, among its supertypes,
  /// and keeps the public methods of the class too. [reason] says who calls
  /// the methods.
  factory EntryPoint.publicMethodsOfSubtypes(
    String supertype, {
    String? package,
    required String reason,
    List<String> files,
  }) = SubtypeEntryPoint;

  /// Creates a rule that keeps the declarations annotated with [annotation],
  /// which one of [packages] declares. It keeps them for [reason] and, in a
  /// type, also keeps the [members].
  ///
  /// The rule compares the name after the `@` with [annotation]. With
  /// [matchesClass], it compares the class of the annotation's object
  /// instead, and counts its subtypes. A rule for `Story` then also keeps
  /// `@DarkStory()` for a subclass, `@StoryAlias()` for a typedef and
  /// `@story` for `const story = Story();`.
  ///
  /// With [argument], the first argument of the constructor call has to be
  /// that string, as `'vm:entry-point'` is in `@pragma('vm:entry-point')`.
  factory EntryPoint.annotationNamed(
    String annotation, {
    required Set<String> packages,
    bool matchesClass,
    String? argument,
    String? reason,
    KeptMembers? members,
    List<String> files,
  }) = AnnotationNamedEntryPoint;

  /// Creates a rule that comes from the `entry-points` setting or from the
  /// project config.
  ///
  /// Name a constructor the way the report prints it, such as `Class.new` or
  /// `Class.named`.
  ///
  /// Throws a [FormatException] if [name] is not an identifier or
  /// `Container.member`, or if it is `Class.Class`. The constructor throws for
  /// a glob that does not parse.
  factory EntryPoint.fromConfig(
    String name, {
    List<String> files = const [],
    String reason = _configReason,
  }) {
    if (name.contains('<')) {
      throw FormatException(
        "'$name': type parameters are not part of a declaration name; write `MyClass.member`, not `MyClass<T>.member`.",
      );
    }
    if (!_qualifiedName.accept(name)) {
      throw FormatException(
        "'$name' is not a declaration name; expected an identifier such as 'registerWith' or 'MyPlugin.registerWith'.",
      );
    }
    if (name.split('.') case [final type, final member] when member == type) {
      throw FormatException(
        "'$name' is not a valid name. Write the unnamed constructor as `$type.new`.",
      );
    }
    return .new(name: name, files: files, reason: reason);
  }

  /// Creates an [EntryPoint.annotationNamed] rule from the `entry-points`
  /// setting. The rule compares the class of the annotation's object, so a
  /// subtype of the class and a constant count too.
  ///
  /// Throws a [FormatException] if [annotation] is not a class name or
  /// [package] is not a package name. The constructor throws for a glob that
  /// does not parse.
  factory EntryPoint.annotationFromConfig(
    String annotation, {
    required String package,
    List<String> files = const [],
    // Code that imports ciach can pass it, although no call here does.
    // ciach:ignore
    String reason = _configReason,
  }) {
    if (annotation.startsWith('@')) {
      throw FormatException(
        "'$annotation': write the class name without `@`, such as `${annotation.substring(1)}`.",
      );
    }
    if (annotation.contains('.') || !_qualifiedName.accept(annotation)) {
      throw FormatException(
        "'$annotation' is not a class name; expected an identifier such as 'Story'.",
      );
    }
    if (!_packageName.accept(package)) {
      throw FormatException(
        "'$package' is not a package name; expected a name such as 'storybook', without `package:`.",
      );
    }
    return .annotationNamed(
      annotation,
      packages: {package},
      matchesClass: true,
      files: files,
      reason: reason,
    );
  }

  static const _configReason = 'listed under `entry-points` in the config file';
  static final _posix = p.Context(style: .posix);
  static final _identifier = pattern(r'a-zA-Z_$') & identifierPart().star();
  static final _qualifiedName =
      (_identifier & (char('.') & _identifier).optional()).end();
  static final _packageName = (pattern('a-z_') & pattern('a-z0-9_').star())
      .end();

  /// The file globs as written; empty matches any file.
  List<String> get files => [for (final glob in _globs) glob.pattern];

  /// Who calls what the rule selects, for `--verbose`, or `null` when the
  /// rule keeps only the [members] of a type that it selects, as the rule for
  /// `@reflectiveTest` does.
  String? get reason;

  /// The members that the rule keeps in a type that it selects, or `null`
  /// for none.
  KeptMembers? get members => null;

  /// The requests that the analysis server has to answer before the rule can
  /// select a declaration.
  Set<ServerLookup> get lookups => const {};

  /// The names after the `@` whose declaring package the analysis server has
  /// to give before the rule can select a declaration.
  Set<String> get annotationNames => const {};

  final List<Glob> _globs;

  /// The conventions applied on every run.
  static final List<EntryPoint> builtIn = [
    .new(name: 'main', reason: 'the program entry point'),
    // `flutter test` generates an in-memory bootstrap that imports the nearest
    // `flutter_test_config.dart` and calls `testExecutable(testMain)`.
    .new(
      name: 'testExecutable',
      files: const ['**/flutter_test_config.dart'],
      reason: 'called by the `flutter test` bootstrap',
    ),
    // Dart 3.10 declares `JSExport` in `dart:_js_annotations`, which
    // `dart:js_interop` exports. `package:js` 0.6 declares its own.
    .annotationNamed(
      'JSExport',
      packages: const {'dart:js_interop', 'dart:_js_annotations', 'js'},
      reason: 'exported to JavaScript by `@JSExport`',
      members: const .new(
        .publicMembers,
        'exported to JavaScript by `@JSExport` on its class',
      ),
    ),
    // The other values of `pragma`, such as `vm:prefer-inline`, keep nothing.
    .annotationNamed(
      'pragma',
      packages: const {'dart:core'},
      argument: 'vm:entry-point',
      reason:
          "marked `@pragma('vm:entry-point')` for native code or reflection",
    ),
    .annotationNamed(
      'reflectiveTest',
      packages: const {'test_reflective_loader'},
      members: const .new(
        .reflectiveTestMethods,
        'run by `defineReflectiveTests`',
      ),
    ),
    StructFieldsEntryPoint(),
  ];

  /// Whether this rule selects [declaration].
  bool _selects(ResolvedDeclaration declaration);

  /// Returns this rule, with [files] in place of its globs.
  EntryPoint _withFiles(List<String> files);

  /// The text that shows what the rule selects to the user.
  String get label;

  /// Whether this rule applies to the file at [relativePath], which is POSIX
  /// and relative to [directory]. The globs are relative to the package root,
  /// and [directory] is a directory in the package, or the package root when it
  /// is empty.
  bool appliesTo(String relativePath, {String directory = ''}) {
    final path = p.posix.normalize(p.posix.join(directory, relativePath));
    return _globs.isEmpty || _globs.any((glob) => glob.matches(path));
  }

  /// Whether this rule selects [declaration] in a file that it applies to. The
  /// path of [declaration] is relative to [directory], as in [appliesTo].
  bool matches(ResolvedDeclaration declaration, {String directory = ''}) =>
      _selects(declaration) &&
      appliesTo(declaration.relativePath, directory: directory);

  /// Why [declaration], which this rule matches, is kept, for `--verbose`,
  /// or `null` when the rule doesn't keep it.
  String? reasonFor(ResolvedDeclaration declaration) => reason;

  /// Why the type that declares [qualified], which this rule matches, is
  /// kept, for `--verbose`.
  String containerReason(String qualified) =>
      'declares the entry point $qualified';

  /// Returns this rule, limited to the package in the directory [prefix].
  /// [prefix] is relative to the scanned root and is escaped as a glob. An
  /// empty [prefix] means the scanned root itself.
  EntryPoint within(String prefix) => prefix.isEmpty
      ? this
      : _withFiles(
          files.isEmpty
              ? ['$prefix/**']
              : [for (final file in files) '$prefix/$file'],
        );

  @override
  String toString() =>
      files.isEmpty ? label : '$label in ${files.join(' or ')}';
}

/// The members of a type that a rule keeps when it selects the type, and
/// who calls them.
final class KeptMembers {
  const KeptMembers(this.selection, this.reason);

  final MemberSelection selection;

  /// Who calls the members, for `--verbose`.
  final String reason;
}

/// Which members of a type a rule keeps.
enum MemberSelection {
  /// Every member, private ones too, which Pigeon reads from a class or an
  /// enum in an input file.
  allMembers,

  /// The public methods, which Serverpod's dispatcher calls.
  publicMethods,

  /// The public members other than constructors, which `@JSExport` on a class
  /// exports to JavaScript.
  publicMembers,

  /// The `external` fields, getters and setters, which define the memory layout
  /// of an FFI struct.
  structFields,

  /// The methods that `defineReflectiveTests` runs, such as `test_parses` and
  /// `setUp`.
  reflectiveTestMethods;

  /// Whether [member] is one of the selected members.
  bool includes(ResolvedDeclaration member) {
    final DocumentSymbol(:name, :kind) = member.symbol;
    return switch (this) {
      allMembers => true,
      structFields =>
        (kind == .field || kind == .property) &&
            member.keywords.contains('external'),
      _ when isPrivateName(name) => false,
      publicMethods => kind == .method,
      publicMembers => kind != .constructor,
      reflectiveTestMethods => kind == .method && isReflectiveTestMethod(name),
    };
  }
}

/// A kind of request that a rule needs the analysis server to answer before
/// it can select a declaration.
enum ServerLookup {
  /// The class of the object that an annotation creates, through a
  /// constructor call or a constant, and its supertypes.
  annotationClasses,

  /// The supertypes of a class.
  supertypes,

  /// Whether a class extends `Struct` or `Union` from `dart:ffi`.
  structs,
}

/// [EntryPoint.builtIn] followed by a project's own rules; the first match
/// wins.
final class EntryPoints {
  /// Creates the rules for a scan of [directory], which is relative to the
  /// directory that the globs of [extra] are relative to. The paths that the
  /// methods take are relative to [directory].
  EntryPoints(List<EntryPoint> extra, {this.directory = ''})
    : _rules = [...EntryPoint.builtIn, ...extra];

  final String directory;
  final List<EntryPoint> _rules;

  /// The first rule that keeps [declaration], or `null` for an ordinary
  /// declaration.
  EntryPoint? match(ResolvedDeclaration declaration) => _rules.firstWhereOrNull(
    (rule) =>
        rule.reason != null && rule.matches(declaration, directory: directory),
  );

  /// The members that the rules keep in [type].
  List<KeptMembers> keptMembersOf(ResolvedDeclaration type) => [
    for (final rule in _rules)
      if (rule.members case final members?
          when rule.matches(type, directory: directory))
        members,
  ];

  /// Returns the requests that the analysis server has to answer in the file
  /// at [relativePath] for the rules that apply to it.
  Set<ServerLookup> lookupsIn(String relativePath) => {
    for (final rule in _rules)
      if (rule.appliesTo(relativePath, directory: directory)) ...rule.lookups,
  };

  /// Returns the names after the `@` whose declaring package the analysis
  /// server has to give in the file at [relativePath] for the rules that
  /// apply to it.
  Set<String> annotationNamesIn(String relativePath) => {
    for (final rule in _rules)
      if (rule.appliesTo(relativePath, directory: directory))
        ...rule.annotationNames,
  };
}
