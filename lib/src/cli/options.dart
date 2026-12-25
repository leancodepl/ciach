import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/option_values.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:config/config.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// A resolved [Configuration] in the types the rest of the tool works in: kind
/// names converted, the inverted flags flipped, the auto-detected ones settled.
class ResolvedOptions {
  const ResolvedOptions({
    required this.rootPath,
    required this.packagePath,
    required this.analysisRootPath,
    required this.includeGlobs,
    required this.excludeGlobs,
    required this.additionalGeneratedGlobs,
    required this.kinds,
    required this.includePublic,
    required this.exportedPackages,
    required this.includeGenerated,
    required this.projectConfig,
    required this.unusedTranslations,
    required this.detected,
    required this.overrides,
    required this.unusedUnionMembers,
    required this.reportToJson,
    required this.transitive,
    required this.entryPoints,
    required this.rangeComments,
    required this.setExitIfChanged,
    required this.ci,
    required this.remove,
    required this.force,
    required this.format,
    required this.color,
    required this.showProgress,
    required this.verbose,
    required this.concurrency,
    required this.dartExecutable,
  });

  /// Package root to analyze, as written. [FinderOptions] normalizes it.
  final String rootPath;

  /// The root of the package that [rootPath] is in, or [rootPath] when it is in
  /// no package. Absolute and normalized.
  final String packagePath;

  /// The directory to analyze within, as written, or `null` for [rootPath]
  /// itself.
  final String? analysisRootPath;

  /// These globs, the [exportedPackages] and the [entryPoints] are relative to
  /// [packagePath].
  final List<String> includeGlobs;
  final List<String> excludeGlobs;
  final List<String> additionalGeneratedGlobs;
  final Set<SymbolKind> kinds;
  final bool includePublic;

  /// Globs of the packages whose API is left out; empty to check every
  /// package's.
  final List<String> exportedPackages;
  final bool includeGenerated;
  final bool projectConfig;
  final bool unusedTranslations;

  /// The entry points and generated files that the package's own config
  /// files declare. It is empty when [projectConfig] is turned off.
  final ProjectConfig detected;

  /// Whether to report `@override` members — inverted for the finder.
  final bool overrides;

  final bool unusedUnionMembers;
  final bool reportToJson;
  final bool transitive;

  /// The project's own entry points, from `entry-points` in the config file.
  final List<EntryPoint> entryPoints;

  /// The project's own pairs of range comments, from `range-comments` in the
  /// config file.
  final List<RangeComments> rangeComments;

  /// Whether findings fail the run. On by default on [ci].
  final bool setExitIfChanged;

  /// The CI service the run is on, or `null` for a local run: `--ci` if given,
  /// else what the environment says.
  final CiRunner? ci;
  final bool remove;
  final bool force;

  /// The output format; by default the CI service's annotation format, where
  /// it has one.
  final String format;

  /// `--color`/`--no-color`, or `null` for auto.
  final bool? color;

  /// Whether to show scan progress. Always `false` when [verbose] is set, whose
  /// durable lines the overwriting progress line would fight with, and off by
  /// default on [ci], whose log keeps every overwrite.
  final bool showProgress;

  /// Whether to narrate the run on stderr. On by default on [ci], where the
  /// log is all there is to go on afterwards.
  final bool verbose;
  final int concurrency;
  final String? dartExecutable;

  /// Returns the options for the finder. The entry points and generated files
  /// from [detected] are added to the ones that the user gave.
  FinderOptions finderOptions({String? dartExecutable}) => .new(
    rootPath: rootPath,
    analysisRootPath: analysisRootPath,
    globRootPath: packagePath,
    includeGlobs: includeGlobs,
    excludeGlobs: excludeGlobs,
    additionalGeneratedGlobs: [
      ...additionalGeneratedGlobs,
      ...unusedTranslations
          ? detected.generatedGlobsExceptTranslations
          : detected.generatedGlobs,
    ],
    kinds: kinds,
    includePublic: includePublic,
    exportedPackages: exportedPackages,
    includeGenerated: includeGenerated,
    skipOverrides: !overrides,
    unusedUnionMembers: unusedUnionMembers,
    reportToJson: reportToJson,
    transitive: transitive,
    entryPoints: [...entryPoints, ...detected.entryPoints],
    translations: unusedTranslations ? detected.translations : const [],
    concurrency: concurrency,
    dartExecutable: dartExecutable ?? this.dartExecutable,
  );
}

/// Resolves every [CiachOption] from the command line [arguments] and
/// [config], the command line winning over the file and the file over the
/// default.
///
/// Throws a [UsageException] listing every problem, from either layer.
CiachConfiguration resolveConfiguration(
  List<String> arguments,
  ConfigFile config,
) => .resolve(
  options: CiachOption.values,
  args: arguments,
  configBroker: config,
);

/// The settings of [configuration]. [detectedCi] is the service the environment
/// says the run is on; `--ci` and `--no-ci` overrule it. [progressDefault]
/// applies when progress is unset, outside CI. [configDirectory] is
/// [ConfigFile.globDirectory].
///
/// The globs on the command line are relative to the scanned path, and those in
/// the config file to [configDirectory], or to the scanned path when it is
/// `null`. The returned options hold them relative to the package root.
ResolvedOptions resolveOptions(
  CiachConfiguration configuration, {
  required bool progressDefault,
  required CiRunner? detectedCi,
  String? configDirectory,
}) {
  final rootPath = configuration.value(CiachOption.path);
  final scannedPath = rootPath.absoluteNormalized;
  final packagePath =
      PackageResolver().packageRootOf(scannedPath) ?? scannedPath;
  String directoryOf(CiachOption<Object?> option) =>
      _globPrefix(switch (configuration.valueSourceType(option)) {
        .config => configDirectory ?? scannedPath,
        _ => scannedPath,
      }, packagePath);
  List<String> globs(CiachOption<List<String>> option) => [
    for (final glob in configuration.value(option))
      p.posix.join(directoryOf(option), glob),
  ];
  final projectConfig = configuration.value(CiachOption.projectConfig);
  final ci = switch (configuration.optionalValue(CiachOption.ci)) {
    null => detectedCi,
    true => detectedCi ?? .other,
    false => null,
  };
  final defaults = ci?.defaults;
  // Already validated by the option; this only splits the values.
  final also = parseAlso(configuration.value(CiachOption.also));
  final verbose =
      configuration.optionalValue(CiachOption.verbose) ??
      defaults?.verbose ??
      false;

  return .new(
    rootPath: rootPath,
    packagePath: packagePath,
    analysisRootPath: configuration.optionalValue(CiachOption.analysisRoot),
    includeGlobs: globs(.include),
    excludeGlobs: globs(.exclude),
    additionalGeneratedGlobs: globs(.generatedGlob),
    // Already validated by the option; this only converts the names.
    kinds: parseKinds(configuration.value(CiachOption.kinds)),
    includePublic: configuration.value(CiachOption.public),
    // An empty value, the command line's way to give none, is no glob.
    exportedPackages: _packageGlobs(
      configuration
          .value(CiachOption.exportedPackages)
          .where((glob) => glob.isNotEmpty),
      directoryOf(.exportedPackages),
    ),
    includeGenerated: configuration.value(CiachOption.generated),
    projectConfig: projectConfig,
    unusedTranslations: configuration.value(CiachOption.unusedTranslations),
    detected: projectConfig
        ? .read(packagePath, scannedPath: scannedPath)
        : .none,
    overrides: also.contains('overrides'),
    unusedUnionMembers: also.contains('union-members'),
    reportToJson: also.contains('tojson'),
    transitive: configuration.value(CiachOption.transitive),
    entryPoints: [
      for (final rule in configuration.value(CiachOption.entryPoints))
        rule.within(directoryOf(.entryPoints)),
    ],
    rangeComments: configuration.value(CiachOption.rangeComments),
    setExitIfChanged:
        configuration.optionalValue(CiachOption.setExitIfChanged) ??
        defaults?.setExitIfChanged ??
        false,
    ci: ci,
    remove: configuration.value(CiachOption.remove),
    force: configuration.value(CiachOption.force),
    format:
        configuration.optionalValue(CiachOption.format) ??
        defaults?.format ??
        formatNames.first,
    color: configuration.optionalValue(CiachOption.color),
    showProgress:
        !verbose &&
        (configuration.optionalValue(CiachOption.progress) ??
            defaults?.showProgress ??
            progressDefault),
    verbose: verbose,
    concurrency: configuration.value(CiachOption.concurrency),
    dartExecutable: configuration.optionalValue(CiachOption.dart),
  );
}

/// Returns [directory] relative to [packagePath], escaped as a glob, or `''`
/// when they are the same.
String _globPrefix(String directory, String packagePath) =>
    switch (relativePosix(directory, packagePath)) {
      '.' => '',
      final relative => escapeGlob(relative),
    };

/// Returns [globs], which match the directories of packages and are relative to
/// the directory [prefix], relative to the package root. For a [prefix] that is
/// not empty, a glob that matches the directory itself, such as `**` or `.`,
/// also selects the package that contains it.
List<String> _packageGlobs(Iterable<String> globs, String prefix) => [
  for (final glob in globs)
    if (prefix.isEmpty)
      glob
    else ...[
      p.posix.normalize(p.posix.join(prefix, glob)),
      if (Glob(glob, context: p.posix).matches('.')) '.',
    ],
];
