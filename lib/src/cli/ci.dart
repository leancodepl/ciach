import 'package:ciach/src/util/files.dart';
import 'package:ciach/src/util/paths.dart';
import 'package:collection/collection.dart';

/// The CI service a run is on, told from the environment variable each one
/// sets, so the defaults can suit a runner rather than a terminal.
enum CiRunner {
  githubActions('GitHub Actions', 'GITHUB_ACTIONS'),
  gitlab('GitLab CI', 'GITLAB_CI'),
  circle('CircleCI', 'CIRCLECI'),
  travis('Travis CI', 'TRAVIS'),
  buildkite('Buildkite', 'BUILDKITE'),
  azurePipelines('Azure Pipelines', 'TF_BUILD'),
  jenkins('Jenkins', 'JENKINS_URL'),
  teamCity('TeamCity', 'TEAMCITY_VERSION'),
  codeBuild('AWS CodeBuild', 'CODEBUILD_BUILD_ID'),
  bitbucket('Bitbucket Pipelines', 'BITBUCKET_BUILD_NUMBER'),
  codemagic('Codemagic', 'CM_BUILD_ID'),

  /// A service known only by the conventional `CI`, or `--ci` outside any.
  other('CI', 'CI');

  const CiRunner(this.label, this.variable);

  /// The service's name, for the log.
  final String label;

  /// The environment variable that identifies it.
  final String variable;

  /// The format that this service turns into annotations, where it has one.
  String? get annotationFormat => switch (this) {
    .githubActions => 'github',
    .azurePipelines => 'azure',
    .teamCity => 'teamcity',
    _ => null,
  };

  /// The environment variable naming the directory this service checked the
  /// repository out to, where it sets one.
  String? get checkoutVariable => switch (this) {
    .githubActions => 'GITHUB_WORKSPACE',
    .gitlab => 'CI_PROJECT_DIR',
    .azurePipelines => 'BUILD_SOURCESDIRECTORY',
    _ => null,
  };

  /// The service [environment] says the process runs on, or `null` for a
  /// local run. A variable counts as set when it is not empty, `false` or `0`.
  static CiRunner? detect(Map<String, String> environment) =>
      values.firstWhereOrNull((runner) => _isSet(environment[runner.variable]));

  static bool _isSet(String? value) => switch (value?.trim().toLowerCase()) {
    null || '' || 'false' || '0' => false,
    _ => true,
  };
}

/// The repository root a CI service resolves report paths from, for a scan of
/// [scanRoot] in a checkout at [checkoutDir]: the outermost directory with a
/// `.git` from [scanRoot] up to [checkoutDir], so a submodule or a nested clone
/// still maps to the checked-out repository, or [checkoutDir] itself when none
/// has one. `null` when [checkoutDir] is unknown or does not hold [scanRoot].
String? checkoutRoot(String scanRoot, {required String? checkoutDir}) {
  if (checkoutDir == null || checkoutDir.isEmpty) {
    return null;
  }
  final checkout = checkoutDir.absoluteNormalized;
  final dir = scanRoot.absoluteNormalized;
  if (!analysisRootContains(checkout, dir)) {
    return null;
  }
  return selfAndAncestors(dir)
          .takeWhile((ancestor) => analysisRootContains(checkout, ancestor))
          .lastWhereOrNull(isRepositoryRoot) ??
      checkout;
}
