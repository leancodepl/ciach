import 'dart:io';

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/project_config/analysis_server_plugin.dart';
import 'package:ciach/src/project_config/build_runner.dart';
import 'package:ciach/src/project_config/build_yaml.dart';
import 'package:ciach/src/project_config/custom_lint.dart';
import 'package:ciach/src/project_config/dart_frog.dart';
import 'package:ciach/src/project_config/flutter_gen_l10n.dart';
import 'package:ciach/src/project_config/flutter_plugin.dart';
import 'package:ciach/src/project_config/flutter_widget_previews.dart';
import 'package:ciach/src/project_config/flutterfire.dart';
import 'package:ciach/src/project_config/pigeon.dart';
import 'package:ciach/src/project_config/project_files.dart';
import 'package:ciach/src/project_config/serverpod.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:ciach/src/workspace/packages.dart';
import 'package:collection/collection.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

/// The entry points and generated files that are declared in a project's
/// pubspec.yaml, build.yaml, l10n.yaml, analysis_options.yaml, firebase.json
/// and Pigeon input files. Files that cannot be parsed are ignored. `Ciach`
/// does not read the project config by itself, so pass [entryPoints] and
/// [generatedGlobs] to `FinderOptions`.
final class ProjectConfig {
  const ProjectConfig({
    this.entryPoints = const [],
    this.generatedGlobs = const [],
    this.translations = const [],
  });

  /// Reads the package at [rootPath] and every package that is nested in it,
  /// such as the members of a pub workspace. Each package is read from its own
  /// files.
  ///
  /// When [rootPath] is a directory in a package, that package is read, and
  /// what its files declare is limited to [rootPath].
  factory ProjectConfig.read(String rootPath) {
    final entryPoints = <EntryPoint>[];
    final generatedGlobs = <String>{};
    final translations = <Translations>[];
    if (!Directory(rootPath).existsSync()) {
      return none;
    }
    final tree = scanPackageTree(rootPath);
    final dirs = packageDirs(rootPath, tree);
    final dartFiles = dartFilesByPackage(rootPath, dirs, tree);
    final root = rootPath.absoluteNormalized;
    final packagePaths = {
      for (final dir in dirs)
        dir: dir.isEmpty ? _packageOf(root) : p.normalize(p.join(root, dir)),
    };
    final pluginDirs = packagePaths.values.expand(analyzerPluginDirs).toSet();
    for (final dir in dirs) {
      final prefix = dir.isEmpty ? '' : escapeGlob(dir);
      final packagePath = packagePaths[dir]!;
      var package = ProjectConfig._package(
        packagePath,
        loadedAsPlugin: pluginDirs.contains(packagePath),
        dartFiles: dartFiles[dir] ?? const [],
      );
      if (dir.isEmpty) {
        package = package._limitedTo(root, packagePath, tree.dartFiles);
      }
      entryPoints.addAll([
        for (final e in package.entryPoints) e.within(prefix),
      ]);
      generatedGlobs.addAll([
        for (final glob in package.generatedGlobs) p.posix.join(prefix, glob),
      ]);
      translations.addAll([
        for (final t in package.translations)
          (
            dartFile: p.posix.join(dir, t.dartFile),
            arbFile: p.posix.join(dir, t.arbFile),
          ),
      ]);
    }
    return ProjectConfig(
      entryPoints: entryPoints,
      generatedGlobs: generatedGlobs.toList(),
      translations: translations,
    );
  }

  /// Reads the package in [packagePath], whose own Dart files are
  /// [dartFiles].
  factory ProjectConfig._package(
    String packagePath, {
    required bool loadedAsPlugin,
    required List<String> dartFiles,
  }) {
    final pubspec = readPubspec(packagePath);
    final buildYamls = readBuildYamls(packagePath);
    final genL10n = readGenL10n(packagePath);
    return ProjectConfig(
      entryPoints: {
        for (final rule in [
          ...flutterPluginEntryPoints(pubspec),
          ...flutterWidgetPreviewEntryPoints(pubspec),
          for (final buildYaml in buildYamls)
            ...buildRunnerEntryPoints(pubspec, buildYaml),
          ...dartFrogEntryPoints(pubspec),
          ...serverpodEntryPoints(pubspec),
          ...analysisServerPluginEntryPoints(
            pubspec,
            loadedAsPlugin: loadedAsPlugin,
          ),
          ...customLintEntryPoints(pubspec),
          ...pigeonEntryPoints(packagePath, pubspec, dartFiles),
        ])
          '$rule': rule,
      }.values.toList(),
      generatedGlobs: {
        ...buildRunnerGeneratedGlobs(packagePath, pubspec, buildYamls),
        ?genL10n?.localesGlob,
        if (genL10n != null) escapeGlob(genL10n.template.dartFile),
        ...flutterFireGeneratedGlobs(packagePath),
      }.toList(),
      translations: [?genL10n?.template],
    );
  }

  /// Returns this config of the package in [packagePath], limited to the
  /// directory [root], which is [packagePath] or is in it. Globs become the paths of the [dartFiles] in
  /// [root] that they match, because a glob that is relative to [packagePath]
  /// can't always be written relative to [root].
  ProjectConfig _limitedTo(
    String root,
    String packagePath,
    Iterable<String> dartFiles,
  ) {
    if (root == packagePath) {
      return this;
    }
    final sorted = dartFiles.sorted();
    List<String> matching(bool Function(String relativePath) matches) => [
      for (final file in sorted)
        if (matches(relativePosix(file, packagePath)))
          escapeGlob(relativePosix(file, root)),
    ];
    final generated = [
      for (final glob in generatedGlobs) Glob(glob, context: p.posix),
    ];
    String fromRoot(String path) =>
        relativePosix(absoluteUnder(path, packagePath), root);
    return .new(
      entryPoints: [
        for (final rule in entryPoints)
          if (rule.files.isEmpty)
            rule
          else if (matching(rule.appliesTo) case final files
              when files.isNotEmpty)
            rule.withFiles(files),
      ],
      generatedGlobs: matching(
        (path) => generated.any((glob) => glob.matches(path)),
      ),
      translations: [
        for (final t in translations)
          (dartFile: fromRoot(t.dartFile), arbFile: fromRoot(t.arbFile)),
      ],
    );
  }

  static const none = ProjectConfig();

  /// Returns the root of the package that [root] is in, or [root] when it is
  /// in no package.
  static String _packageOf(String root) =>
      PackageResolver().packageRootOf(root) ?? root;

  final List<EntryPoint> entryPoints;

  /// POSIX globs that are relative to the scanned root. They also match the
  /// Dart files of [translations].
  final List<String> generatedGlobs;

  final List<Translations> translations;

  List<String> get generatedGlobsExceptTranslations {
    final templates = {for (final t in translations) escapeGlob(t.dartFile)};
    return generatedGlobs.whereNot(templates.contains).toList();
  }
}
