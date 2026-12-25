import 'dart:io';

import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/option_values.dart';
import 'package:ciach/src/cli/removed_options.dart';
import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/source/comment_stripping.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:config/config.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// Every key a config file may contain, following [CiachOption].
final configKeys = {for (final option in CiachOption.values) ?option.configKey};

/// The config-file layer of option resolution: a [ConfigurationBroker] over the
/// settings of a `ciach.yaml`.
///
/// Where to look for that file, whether to read it at all, and reporting a
/// malformed one against its path stay ciach's own business; the command line
/// beating it, and its defaults, are `package:config`'s.
class ConfigFile implements ConfigurationBroker<CiachOption<dynamic>> {
  const ConfigFile._({
    required this.settings,
    required this.path,
    required this.ignored,
    this.directoryAbove,
  });

  /// Creates a config that sets nothing, from nowhere.
  const ConfigFile.empty()
    : settings = const {},
      path = null,
      ignored = false,
      directoryAbove = null;

  /// Parses [source], read from the file [origin], which names it in errors.
  ///
  /// Throws a [FormatException] on anything but a map of known keys with values
  /// their options accept.
  factory ConfigFile.parse(String source, {required String origin}) {
    final Object? document;
    try {
      document = loadYaml(source, sourceUrl: .file(origin));
    } on YamlException catch (e) {
      throw FormatException('$origin: not valid YAML: ${e.message}');
    }

    // An empty file parses to null; that is no settings, not an error.
    if (document == null) {
      return ._(settings: const {}, path: origin, ignored: false);
    }
    if (document is! Map) {
      throw FormatException('$origin: the top level must be a map of options.');
    }

    final settings = <String, Object?>{
      for (final entry in document.entries)
        // A valueless key (`public:`) counts as unset, and YAML collections
        // are unwrapped to plain Dart ones.
        if (entry.value case final value?)
          '${entry.key}': value is Iterable ? value.toList() : value,
    };
    if (removedKeys.firstWhereOrNull(settings.containsKey) case final key?) {
      throw FormatException(
        '$origin: `$key` was removed: ${removedOptionAdvice(key, settings[key], inConfig: true)}.',
      );
    }

    final unknown = settings.keys.whereNot(configKeys.contains).toList();
    if (unknown.isNotEmpty) {
      final valid = (configKeys.toList()..sort()).join(', ');
      throw FormatException(
        '$origin: unknown ${pluralWord(unknown.length, 'option', 'options')} ${unknown.map((key) => "'$key'").join(', ')}. Valid options: $valid.',
      );
    }

    final file = ConfigFile._(settings: settings, path: origin, ignored: false);

    // Resolution only asks for the keys it needs, so without checking the whole
    // file here, a bad value under an overridden option would go unreported.
    file.settings.keys.forEach(file._typedValue);
    return file;
  }

  /// Finds and reads the config file for a run: [explicitPath] from `--config`
  /// if given, else [configFileName] in [projectDir] or in the nearest
  /// directory above it, up to the root of the package that [projectDir] is in.
  ///
  /// With [ignore] the file is located but never read, so `--verbose` can name
  /// what `--no-config` skipped and an unparseable file is no error.
  ///
  /// Throws a [FormatException] if [explicitPath] is missing or the file cannot
  /// be read or parsed.
  static ConfigFile load({
    required String projectDir,
    String? explicitPath,
    bool ignore = false,
  }) {
    if (explicitPath != null && !ignore) {
      final file = File(explicitPath);
      if (!file.existsSync()) {
        throw FormatException('Config file does not exist: $explicitPath');
      }
      return _read(file);
    }

    final own = File(p.join(projectDir, configFileName));
    final above = own.existsSync() ? null : _directoryAbove(projectDir);
    final discovered = switch (above) {
      null when own.existsSync() => own,
      null => null,
      final directory => File(p.relative(p.join(directory, configFileName))),
    };
    if (ignore) {
      return ._(settings: const {}, path: discovered?.path, ignored: true);
    }
    if (discovered == null) {
      return const .empty();
    }
    final file = _read(discovered);
    return ._(
      settings: file.settings,
      path: file.path,
      ignored: false,
      directoryAbove: above,
    );
  }

  /// Returns the nearest directory above [projectDir] that holds a
  /// [configFileName], up to the root of the package that [projectDir] is in,
  /// or `null` when there is none. The directory is absolute.
  static String? _directoryAbove(String projectDir) {
    final start = projectDir.absoluteNormalized;
    final package = PackageResolver().packageRootOf(start);
    if (package == null) {
      return null;
    }
    for (var directory = start; directory != package;) {
      directory = p.dirname(directory);
      if (File(p.join(directory, configFileName)).existsSync()) {
        return directory;
      }
    }
    return null;
  }

  /// Parses [file], naming it in a read or parse failure.
  static ConfigFile _read(File file) {
    try {
      return .parse(file.readAsStringSync(), origin: file.path);
    } on FileSystemException catch (e) {
      throw FormatException(
        'Cannot read config file ${file.path}: ${e.message}',
      );
    }
  }

  /// What the file sets, keyed by config key, in the order it set them.
  final Map<String, Object?> settings;

  /// The file the [settings] came from, or that [ignored] skipped; `null` when
  /// there was no config file at all.
  final String? path;

  /// Whether `--no-config` skipped a file, leaving it unread.
  final bool ignored;

  /// The directory that holds the file, absolute, when it is above the scanned
  /// one, and `null` otherwise.
  final String? directoryAbove;

  /// The directory that the globs in a file in [directoryAbove] are relative
  /// to: the `path` in the file, or else [directoryAbove] itself. It is `null`
  /// when [directoryAbove] is `null`, and the globs are then relative to the
  /// scanned path.
  String? get globDirectory => directoryAbove?.let(
    (above) => p.join(above, _string('path') ?? '.').absoluteNormalized,
  );

  /// The value for [key], a JSON pointer such as `/public`.
  @override
  Object? valueOrNull(String key, CiachConfiguration cfg) {
    final name = key.startsWith('/') ? key.substring(1) : key;
    final value = _typedValue(name);
    final above = directoryAbove;
    return above == null
        ? value
        : switch (_optionFor(name)) {
            // The user scans a directory in the package, not the path that the
            // file names.
            .path => null,
            // The path is relative to the working directory, as in a file in
            // the scanned path. The user may have written it for a run in the
            // directory of the file, so the uses count in both directories.
            .analysisRoot => (value as String?)?.let(
              (path) => commonAncestor([
                path.absoluteNormalized,
                p.join(above, path).absoluteNormalized,
              ]),
            ),
            _ => value,
          };
  }

  /// The value under [key], as the type its option takes.
  ///
  /// The type comes from the option, not the value, so that `exclude: ['a']`
  /// arrives as the `List<String>` the option needs rather than a
  /// `List<dynamic>`, and a mismatch names the file and the key.
  ///
  /// The first ones accept less than their type allows, and `package:config`
  /// keeps its own validators internal, so they reuse what the options declare.
  Object? _typedValue(String key) => switch (_optionFor(key)) {
    .format => _oneOf(key, formatNames),
    .kinds => _kinds(key),
    .entryPoints => _entryPoints(key),
    .rangeComments => _rangeComments(key),
    .concurrency => _positiveInt(key),
    final option => switch (option.option) {
      FlagOption() => _boolean(key),
      IntOption() => _positiveInt(key),
      MultiOption() => _strings(key),
      _ => _string(key),
    },
  };

  CiachOption<dynamic> _optionFor(String key) =>
      .values.firstWhere((option) => option.configKey == key);

  bool? _boolean(String key) => switch (settings[key]) {
    null => null,
    final bool value => value,
    final other => _wrong(key, 'true or false', other),
  };

  String? _string(String key) => _stringAt(key, settings[key]);

  String? _stringAt(String at, Object? value) => switch (value) {
    null => null,
    final String value => value,
    final other => _wrong(at, 'a string', other),
  };

  /// The strings under [key], accepting a bare string as a one-element list.
  List<String>? _strings(String key) => switch (settings[key]) {
    null => null,
    final String value => [value],
    final Iterable<Object?> values => [
      for (final value in values)
        if (value is String) value else _wrong(key, 'a list of strings', value),
    ],
    final other => _wrong(key, 'a list of strings', other),
  };

  /// The string under [key], which has to be one of [allowed].
  String? _oneOf(String key, List<String> allowed) {
    final value = _string(key);
    if (value != null && !allowed.contains(value)) {
      throw FormatException(
        "$path: '$key' must be one of ${allowed.join(', ')}, got '$value'.",
      );
    }
    return value;
  }

  /// The kind names under [key], validated but not yet converted.
  List<String>? _kinds(String key) {
    final values = _strings(key);
    if (values != null) {
      try {
        parseKinds(values);
      } on FormatException catch (e) {
        throw FormatException("$path: '$key': ${e.message}");
      }
    }
    return values;
  }

  /// The rules under [key]: `{name: …, glob: …}` or
  /// `{annotation: …, glob: …}` maps, `glob` one glob, a list of them, or
  /// absent for any file.
  List<EntryPoint>? _entryPoints(String key) => switch (settings[key]) {
    null => null,
    final Iterable<Object?> rules => [
      for (final (i, rule) in rules.indexed) _entryPoint('$key[$i]', rule),
    ],
    final other => _wrong(
      key,
      'a list of `{name, glob}` or `{annotation, glob}` rules',
      other,
    ),
  };

  static const _nameRuleKeys = {'name', 'glob'};

  static const _annotationRuleKeys = {'annotation', 'package', 'glob'};

  EntryPoint _entryPoint(String at, Object? rule) => switch (rule) {
    {'name': final String name} when _nameRuleKeys.containsAll(rule.keys) =>
      _rule(at, rule['glob'], (files) => .fromConfig(name, files: files)),
    {'annotation': final String annotation}
        when _annotationRuleKeys.containsAll(rule.keys) =>
      _rule(
        at,
        rule['glob'],
        (files) => .annotationFromConfig(
          annotation,
          package:
              _stringAt('$at.package', rule['package']) ??
              (throw FormatException(
                "$path: '$at' needs `package:`, the package that declares `$annotation`, such as `package: stories`.",
              )),
          files: files,
        ),
      ),
    _ => throw FormatException(
      "$path: '$at' must be `{name: <declaration>, glob: <glob, list of globs, or none>}` or `{annotation: <class>, package: <package>, glob: <glob, list of globs, or none>}`, got $rule.",
    ),
  };

  /// Returns the rule that [create] makes from the files that [glob] lists.
  EntryPoint _rule(
    String at,
    Object? glob,
    EntryPoint Function(List<String> files) create,
  ) {
    final files = switch (glob) {
      null => const <String>[],
      final String one => [one],
      final Iterable<Object?> many when many.every((g) => g is String) =>
        many.cast<String>().toList(),
      final other => _wrong('$at.glob', 'a glob or a list of globs', other),
    };
    try {
      return create(files);
    } on FormatException catch (e) {
      // The glob package's error carries the glob as its source; name it.
      final about = e.source is String ? "glob '${e.source}': " : '';
      throw FormatException("$path: '$at': $about${e.message}");
    }
  }

  /// The pairs under [key], each a `{start: …, end: …}` map.
  List<RangeComments>? _rangeComments(String key) => switch (settings[key]) {
    null => null,
    final Iterable<Object?> pairs => [
      for (final (i, pair) in pairs.indexed)
        _rangeCommentPair('$key[$i]', pair),
    ],
    final other => _wrong(key, 'a list of `{start, end}` pairs', other),
  };

  RangeComments _rangeCommentPair(String at, Object? pair) {
    if (pair case {
      'start': final String start,
      'end': final String end,
    } when pair.length == 2) {
      try {
        return .new(start: start, end: end);
      } on FormatException catch (e) {
        throw FormatException("$path: '$at': ${e.message}");
      }
    }
    throw FormatException(
      "$path: '$at' must be `{start: <comment>, end: <comment>}`, got $pair.",
    );
  }

  int? _positiveInt(String key) => switch (settings[key]) {
    null => null,
    final int value && > 0 => value,
    final other => _wrong(key, 'a positive integer', other),
  };

  /// Reports the wrong type, naming the file and the key.
  Never _wrong(String key, String expected, Object? value) =>
      throw FormatException(
        "$path: '$key' must be $expected, got ${_describe(value)}.",
      );

  static String _describe(Object? value) => switch (value) {
    null => 'null',
    String() => 'a string',
    bool() => 'a boolean',
    num() => 'a number',
    Iterable() => 'a list',
    Map() => 'a map',
    _ => '$value',
  };
}
