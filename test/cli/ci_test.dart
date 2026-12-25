import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/src/cli/ci.dart';
import 'package:path/path.dart' as p;
import 'package:test/scaffolding.dart';

import '../support/temp_dir.dart';

void main() {
  group('CiRunner.detect', () {
    test('is null outside CI', () {
      check(CiRunner.detect(const {})).isNull;
      check(CiRunner.detect(const {'HOME': '/home/me'})).isNull;
    });

    test('recognizes each service by its own variable', () {
      for (final runner in CiRunner.values) {
        check(CiRunner.detect({runner.variable: 'true'})).equals(runner);
      }
      check(
        CiRunner.detect(const {'JENKINS_URL': 'https://ci.example.com/'}),
      ).equals(.jenkins);
      check(
        CiRunner.detect(const {'TF_BUILD': 'True'}),
      ).equals(.azurePipelines);
      // Codemagic sets CI too; its own variable names it.
      check(
        CiRunner.detect(const {'CI': 'true', 'CM_BUILD_ID': 'a1b2c3'}),
      ).equals(.codemagic);
    });

    test('names the service over the conventional CI', () {
      check(
        CiRunner.detect(const {'CI': 'true', 'GITHUB_ACTIONS': 'true'}),
      ).equals(.githubActions);
      check(CiRunner.detect(const {'CI': '1'})).equals(.other);
    });

    test('an empty, false or 0 variable is unset', () {
      for (final value in ['', ' ', 'false', 'FALSE', '0']) {
        check(CiRunner.detect({'CI': value}), because: "'$value'").isNull;
        check(
          CiRunner.detect({'GITHUB_ACTIONS': value}),
          because: "'$value'",
        ).isNull;
      }
      // …unless another one says otherwise.
      check(
        CiRunner.detect(const {'GITHUB_ACTIONS': 'false', 'CI': 'true'}),
      ).equals(.other);
    });
  });

  test('the defaults are the same everywhere, bar the format', () {
    for (final runner in CiRunner.values) {
      final defaults = runner.defaults;
      check(defaults, because: runner.label)
        ..has('setExitIfChanged', (r) => r.setExitIfChanged).isTrue
        ..has('verbose', (r) => r.verbose).isTrue
        ..has('showProgress', (r) => r.showProgress).isFalse
        ..has('format', (r) => r.format).equals(switch (runner) {
          .githubActions => 'github',
          .azurePipelines => 'azure',
          .teamCity => 'teamcity',
          _ => null,
        });
    }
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
    late String tmp;
    setUp(() => tmp = createTempDir().path);

    String dir(String path) =>
        (Directory(p.join(tmp, path))..createSync(recursive: true)).path;
    void gitFile(String path) =>
        File(p.join(dir(path), '.git')).writeAsStringSync('gitdir: x');

    test('is unknown without a checkout, or outside it', () {
      check(checkoutRoot(dir('repo/pkg'), checkoutDir: null)).isNull;
      check(checkoutRoot(dir('repo/pkg'), checkoutDir: '')).isNull;
      check(checkoutRoot(dir('other'), checkoutDir: dir('repo'))).isNull;
    });

    test('is the checkout of a plain clone', () {
      dir('repo/.git');
      check(
        checkoutRoot(dir('repo/pkg'), checkoutDir: dir('repo')),
      ).equals(dir('repo'));
    });

    test('is the superproject, not a submodule in it', () {
      dir('repo/.git');
      gitFile('repo/sub');
      check(
        checkoutRoot(dir('repo/sub/pkg'), checkoutDir: dir('repo')),
      ).equals(dir('repo'));
    });

    test('is the clone in a subdirectory of the checkout', () {
      // actions/checkout with `path:`, or one of several Azure repositories.
      dir('workspace/repo/.git');
      check(
        checkoutRoot(dir('workspace/repo/pkg'), checkoutDir: dir('workspace')),
      ).equals(dir('workspace/repo'));
    });

    test('is the checkout when there is no repository', () {
      check(
        checkoutRoot(dir('workspace/pkg'), checkoutDir: dir('workspace')),
      ).equals(dir('workspace'));
    });

    test('stops at the checkout', () {
      dir('.git');
      check(
        checkoutRoot(dir('workspace/pkg'), checkoutDir: dir('workspace')),
      ).equals(dir('workspace'));
    });
  });
}
