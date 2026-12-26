import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/options.dart';
import 'package:ciach/src/model/unused_declaration.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:ciach/src/util/plural.dart';
import 'package:collection/collection.dart';
import 'package:config/config.dart';
import 'package:pro_lsp/pro_lsp.dart' show SymbolKind;

/// The `--verbose` account of the config file: read (and what it set), skipped,
/// or missing from [projectDir], which is named so a file that sits elsewhere
/// and silently didn't apply is obvious.
List<String> describeConfigSource(
  ConfigFile config, {
  required String projectDir,
}) {
  final path = config.path;

  if (config.ignored) {
    return [
      if (path != null)
        'Ignoring the config file $path (--no-config).'
      else
        'Ignoring any config file (--no-config); there is no $configFileName in $projectDir anyway.',
    ];
  }

  if (path == null) {
    return [
      'No $configFileName in $projectDir; using command-line arguments and built-in defaults.',
    ];
  }

  final settings = config.settings;
  return [
    'Read config from $path.',
    if (settings.isEmpty)
      '  It sets nothing; using command-line arguments and built-in defaults.'
    else ...[
      '  It sets ${plural(settings.length, 'option', 'options')}:',
      for (final entry in settings.entries)
        '    ${entry.key}: ${_value(entry.value)}',
    ],
  ];
}

/// The `--verbose` account of CI detection: the service [resolved] settled on,
/// how, and the defaults that changes; or the variable `--no-ci` overruled.
/// Nothing for a plain local run. [detected] is what the environment said.
List<String> describeCi(
  ResolvedOptions resolved, {
  required CiRunner? detected,
}) {
  final ci = resolved.ci;
  if (ci == null) {
    return [
      if (detected != null)
        'Treating the run as local (--no-ci), although ${detected.variable} is set.',
    ];
  }
  final how = ci == detected ? '${ci.variable} is set' : '--ci';
  final format =
      ci.annotationFormat?.let((format) => ', --format to $format') ?? '';
  return [
    'On ${ci.label} ($how): --set-exit-if-changed defaults to on, --verbose to on, progress to off$format.',
  ];
}

/// The `--verbose` rundown of the run's settings: one line per config key, each
/// naming the layer its value came from.
///
/// [resolved] supplies the values, [configuration] their layers, and
/// [analysisRoot] and [dartExecutable] the directory and the `dart` only the
/// caller can resolve.
List<String> describeSettings(
  CiachConfiguration configuration,
  ResolvedOptions resolved, {
  required String analysisRoot,
  required String dartExecutable,
}) => [
  'Settings for this run:',
  for (final option in CiachOption.values)
    if (option.configKey case final key?)
      '  $key: ${_setting(option, configuration, resolved, analysisRoot, dartExecutable)} (${_source(configuration.valueSourceType(option))})${_detected(option, resolved)}',
];

/// Returns the values that the project config adds to [option], formatted for
/// the list of settings. Returns an empty string when the project config adds
/// no values.
String _detected(CiachOption<dynamic> option, ResolvedOptions resolved) {
  final values = switch (option) {
    .entryPoints => resolved.detectedEntryPoints,
    .generatedGlob => resolved.detectedGeneratedGlobs,
    _ => const <Object>[],
  };
  return values.isEmpty ? '' : '; ${_value(values)} (project config)';
}

/// The value of [option] as the run uses it, with the root made absolute, the
/// kinds as labels, and the auto-detected flags as they settled.
String _setting(
  CiachOption<dynamic> option,
  CiachConfiguration configuration,
  ResolvedOptions resolved,
  String analysisRoot,
  String dartExecutable,
) => switch (option) {
  .path => resolved.finder.rootPath,
  .analysisRoot => analysisRoot,
  .exportedPackages => _value(resolved.finder.exportedPackages),
  .also => _value([
    if (!resolved.finder.skipOverrides) 'overrides',
    if (resolved.finder.reportToJson) 'tojson',
    if (resolved.finder.unusedUnionMembers) 'union-members',
  ]),
  .setExitIfChanged => '${resolved.setExitIfChanged}',
  .ci => '${resolved.ci != null}',
  .exclude => _value(resolved.finder.excludeGlobs),
  .include => _value(resolved.finder.includeGlobs),
  .generatedGlob => _value(resolved.additionalGeneratedGlobs),
  .entryPoints => _value(resolved.entryPoints),
  .kinds => _kinds(resolved.finder.kinds),
  .format => resolved.format,
  .color => resolved.color?.toString() ?? 'auto',
  .progress => '${resolved.showProgress}',
  .verbose => '${resolved.verbose}',
  .dart => dartExecutable,
  // Used as they were set.
  .public ||
  .generated ||
  .projectConfig ||
  .unusedTranslations ||
  .transitive ||
  .remove ||
  .force ||
  .rangeComments ||
  .concurrency => _value(configuration.value(option)),
  // No config key, so never listed; spelled out so a new option must be too.
  .version || .config || .noConfig => '',
};

/// Where a value came from, in the user's words.
String _source(ValueSourceType source) => switch (source) {
  .arg => 'command line',
  .config => 'config file',
  .envVar => 'environment',
  .preset || .custom => 'preset',
  .defaultValue => 'default',
  .noValue => 'auto-detected',
};

/// A value as the log reads it: an empty list is `(none)`, a full one is
/// comma-separated, and a map keeps its braces.
String _value(Object? value) => switch (value) {
  [] => '(none)',
  List() => value.map(_value).join(', '),
  Map() =>
    '{${value.entries.map((e) => '${e.key}: ${_value(e.value)}').join(', ')}}',
  _ => '$value',
};

/// The kind labels, sorted.
String _kinds(Set<SymbolKind> kinds) =>
    kinds.map((kind) => kind.label).sorted().join(', ');
