import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:ciach/src/util/extensions.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  group('CiRunner.detect', () {
    test('recognizes each service by its own variable', () {
      check({
        for (final runner in CiRunner.values)
          runner: CiRunner.detect({runner.variable: 'true'}),
      }).deepEquals({for (final runner in CiRunner.values) runner: runner});
    });

    test('returns the service that the environment names, if any', () {
      const expected = <Map<String, String>, CiRunner?>{
        {}: null,
        {'HOME': '/home/me'}: null,
        {'JENKINS_URL': 'https://ci.example.com/'}: .jenkins,
        {'TF_BUILD': 'True'}: .azurePipelines,
        {'CI': '1'}: .other,
        // The variable of the service wins over the conventional `CI`.
        {'CI': 'true', 'GITHUB_ACTIONS': 'true'}: .githubActions,
        {'CI': 'true', 'CM_BUILD_ID': 'a1b2c3'}: .codemagic,
        {'CI': 'true', 'GITHUB_ACTIONS': 'false'}: .other,
      };

      check({
        for (final environment in expected.keys)
          environment: CiRunner.detect(environment),
      }).deepEquals(expected);
    });

    test('an empty, false or 0 variable is unset', () {
      check({
        for (final value in ['', ' ', 'false', 'FALSE', '0'])
          for (final variable in ['CI', 'GITHUB_ACTIONS'])
            (variable, value): ?CiRunner.detect({variable: value}),
      }).isEmpty;
    });
  });

  test('the defaults are the same for every service, except the format', () {
    const formats = {
      CiRunner.githubActions: 'github',
      CiRunner.azurePipelines: 'azure',
      CiRunner.teamCity: 'teamcity',
    };

    check({
      for (final runner in CiRunner.values) runner: runner.defaults,
    }).deepEquals({
      for (final runner in CiRunner.values)
        runner: (
          setExitIfChanged: true,
          verbose: true,
          showProgress: false,
          format: formats[runner],
        ),
    });
  });

  test(
    '`checkoutVariable` names the checkout variable of each service that sets one',
    () {
      check({
        for (final runner in CiRunner.values) runner: ?runner.checkoutVariable,
      }).deepEquals({
        CiRunner.githubActions: 'GITHUB_WORKSPACE',
        CiRunner.gitlab: 'CI_PROJECT_DIR',
        CiRunner.azurePipelines: 'BUILD_SOURCESDIRECTORY',
      });
    },
  );

  group('checkoutRoot', () {
    /// Returns the [checkoutRoot] of a scan of [scanRoot] in [checkout], with
    /// a `.git` directory at [gitDir] and a `.git` file at [gitFile]. All
    /// paths, the returned one included, are relative to a temporary directory.
    String? rootOf(
      String scanRoot, {
      required String checkout,
      String? gitDir,
      String? gitFile,
    }) {
      final tmp = createTempDir();
      if (gitDir != null) {
        Directory(p.join(tmp.path, gitDir)).createSync(recursive: true);
      }
      if (gitFile != null) {
        tmp.write(gitFile, 'gitdir: x');
      }
      return checkoutRoot(
        p.join(tmp.path, scanRoot),
        checkoutDir: p.join(tmp.path, checkout),
      )?.let((root) => p.relative(root, from: tmp.path));
    }

    test('is unknown without a checkout, or outside it', () {
      check((
        checkoutRoot('repo/pkg', checkoutDir: null),
        checkoutRoot('repo/pkg', checkoutDir: ''),
        rootOf('other', checkout: 'repo'),
      )).equals((null, null, null));
    });

    test('is the checkout of a plain clone', () {
      check(
        rootOf('repo/pkg', checkout: 'repo', gitDir: 'repo/.git'),
      ).equals('repo');
    });

    test('is the superproject, not a submodule in it', () {
      check(
        rootOf(
          'repo/sub/pkg',
          checkout: 'repo',
          gitDir: 'repo/.git',
          gitFile: 'repo/sub/.git',
        ),
      ).equals('repo');
    });

    test('is the clone in a subdirectory of the checkout', () {
      // actions/checkout with `path:`, or one of several Azure repositories.
      check(
        rootOf(
          'workspace/repo/pkg',
          checkout: 'workspace',
          gitDir: 'workspace/repo/.git',
        ),
      ).equals('workspace/repo');
    });

    test('is the checkout when there is no repository', () {
      check(rootOf('workspace/pkg', checkout: 'workspace')).equals('workspace');
    });

    test('stops at the checkout', () {
      check(
        rootOf('workspace/pkg', checkout: 'workspace', gitDir: '.git'),
      ).equals('workspace');
    });
  });
}
