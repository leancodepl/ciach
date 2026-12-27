import 'dart:io';

import 'package:ciach/src/conventions/entry_points.dart';
import 'package:ciach/src/conventions/gen_l10n.dart';
import 'package:ciach/src/project_config/analysis_server_plugin.dart';
import 'package:ciach/src/project_config/build_runner.dart';
import 'package:ciach/src/project_config/build_yaml.dart';
import 'package:ciach/src/project_config/custom_lint.dart';
import 'package:ciach/src/project_config/dart_frog.dart';
import 'package:ciach/src/project_config/flutter_gen_assets.dart';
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
import 'package:path/path.dart' as p;

/// The entry points and generated files that are declared in a project's
/// pubspec.yaml, build.yaml, l10n.yaml, analysis_options.yaml, firebase.json
/// and Pigeon input files, and the files that ciach scans for unused
/// translations and assets. Files that cannot be parsed are ignored. `Ciach`
/// does not read the project config by itself, so pass the lists to
/// `FinderOptions`.
final class ProjectConfig {
  const ProjectConfig({
    this.entryPoints = const [],
    this.generatedGlobs = const [],
    this.translations = const [],
    this.flutterGenFiles = const [],
  });

  /// Reads the package at [rootPath] and every package that is nested in it,
  /// such as the members of a pub workspace. Each package is read from its own
  /// files.
  ///
  /// When only the directory [scannedPath] in [rootPath] is scanned, a directory
  /// outside [scannedPath] that can't be listed is left out.
  factory ProjectConfig.read(String rootPath, {String? scannedPath}) {
    final entryPoints = <EntryPoint>[];
    final generatedGlobs = <String>{};
    final translations = <Translations>[];
    final flutterGenFiles = <String>[];
    if (!Directory(scannedPath ?? rootPath).existsSync()) {
      return none;
    }
    final tree = scanNestedTrees(
      rootPath: scannedPath ?? rootPath,
      outerRoot: rootPath,
    );
    final dirs = packageDirs(rootPath, tree);
    final dartFiles = dartFilesByPackage(rootPath, dirs, tree);
    final pluginDirs = {
      for (final dir in dirs) ...analyzerPluginDirs(p.join(rootPath, dir)),
    };
    for (final dir in dirs) {
      final prefix = dir.isEmpty ? '' : escapeGlob(dir);
      final packagePath = p.normalize(p.join(rootPath, dir));
      final package = ProjectConfig._package(
        packagePath,
        loadedAsPlugin: pluginDirs.contains(packagePath),
        dartFiles: dartFiles[dir] ?? const [],
      );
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
      flutterGenFiles.addAll([
        for (final file in package.flutterGenFiles) p.posix.join(dir, file),
      ]);
    }
    return ProjectConfig(
      entryPoints: entryPoints,
      generatedGlobs: generatedGlobs.toList(),
      translations: translations,
      flutterGenFiles: flutterGenFiles,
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
      flutterGenFiles: flutterGenAssetFiles(packagePath, dartFiles),
    );
  }

  static const none = ProjectConfig();

  final List<EntryPoint> entryPoints;

  /// POSIX globs that are relative to the scanned root. They also match the
  /// Dart files of [translations].
  final List<String> generatedGlobs;

  final List<Translations> translations;

  /// The files that FlutterGen generated for assets, as POSIX paths that are
  /// relative to the scanned root.
  final List<String> flutterGenFiles;

  List<String> get generatedGlobsExceptTranslations {
    final templates = {for (final t in translations) escapeGlob(t.dartFile)};
    return generatedGlobs.whereNot(templates.contains).toList();
  }
}
