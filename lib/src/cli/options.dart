import 'package:ciach/ciach.dart';
import 'package:ciach/src/cli/args.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/cli/config.dart';
import 'package:ciach/src/cli/option_values.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:config/config.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// A resolved [Configuration] in the types the rest of the tool works in: the
/// options of the [finder], and the settings of the CLI around it, with the
/// auto-detected ones settled.
class ResolvedOptions {
  const ResolvedOptions({
    required this.finder,
    required this.entryPoints,
    required this.additionalGeneratedGlobs,
    required this.detectedEntryPoints,
    required this.detectedGeneratedGlobs,
    required this.rangeComments,
    required this.setExitIfChanged,
    required this.ci,
    required this.remove,
    required this.force,
    required this.format,
    required this.color,
    required this.showProgress,
    required this.verbose,
  });

  /// The options for the finder. Its globs and entry points are relative to the
  /// root of the package that the scanned path is in, and include
  /// [detectedEntryPoints] and [detectedGeneratedGlobs].
  final FinderOptions finder;

  /// The entry points and generated files that the user gave.
  final List<EntryPoint> entryPoints;
  final List<String> additionalGeneratedGlobs;

  /// The entry points and generated files that the package's own config files
  /// declare. They are empty when `project-config` is turned off.
  final List<EntryPoint> detectedEntryPoints;
  final List<String> detectedGeneratedGlobs;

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
  final ProjectConfig detected = configuration.value(CiachOption.projectConfig)
      ? .read(packagePath, scannedPath: scannedPath)
      : .none;
  final unusedTranslations = configuration.value(
    CiachOption.unusedTranslations,
  );
  final detectedGeneratedGlobs = unusedTranslations
      ? detected.generatedGlobsExceptTranslations
      : detected.generatedGlobs;
  final additionalGeneratedGlobs = globs(.generatedGlob);
  final entryPoints = [
    for (final rule in configuration.value(CiachOption.entryPoints))
      rule.within(directoryOf(.entryPoints)),
  ];
  final ci = switch (configuration.optionalValue(CiachOption.ci)) {
    null => detectedCi,
    true => detectedCi ?? .other,
    false => null,
  };
  // Already validated by the option; this only splits the values.
  final also = parseAlso(configuration.value(CiachOption.also));
  // On CI, findings fail the run, the log explains it, and the progress line
  // stays off, since a log keeps every overwrite.
  final onCi = ci != null;
  final verbose = configuration.optionalValue(CiachOption.verbose) ?? onCi;

  return .new(
    finder: .new(
      rootPath: rootPath,
      analysisRootPath: configuration.optionalValue(CiachOption.analysisRoot),
      globRootPath: packagePath,
      includeGlobs: globs(.include),
      excludeGlobs: globs(.exclude),
      additionalGeneratedGlobs: [
        ...additionalGeneratedGlobs,
        ...detectedGeneratedGlobs,
      ],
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
      skipOverrides: !also.contains('overrides'),
      unusedUnionMembers: also.contains('union-members'),
      reportToJson: also.contains('tojson'),
      transitive: configuration.value(CiachOption.transitive),
      entryPoints: [...entryPoints, ...detected.entryPoints],
      translations: unusedTranslations ? detected.translations : const [],
      flutterGenFiles: detected.flutterGenFiles,
      concurrency: configuration.value(CiachOption.concurrency),
      dartExecutable: configuration.optionalValue(CiachOption.dart),
    ),
    entryPoints: entryPoints,
    additionalGeneratedGlobs: additionalGeneratedGlobs,
    detectedEntryPoints: detected.entryPoints,
    detectedGeneratedGlobs: detectedGeneratedGlobs,
    rangeComments: configuration.value(CiachOption.rangeComments),
    setExitIfChanged:
        configuration.optionalValue(CiachOption.setExitIfChanged) ?? onCi,
    ci: ci,
    remove: configuration.value(CiachOption.remove),
    force: configuration.value(CiachOption.force),
    format:
        configuration.optionalValue(CiachOption.format) ??
        ci?.annotationFormat ??
        formatNames.first,
    color: configuration.optionalValue(CiachOption.color),
    showProgress:
        !verbose &&
        (configuration.optionalValue(CiachOption.progress) ??
            (!onCi && progressDefault)),
    verbose: verbose,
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
