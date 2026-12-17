import 'dart:io';

import 'package:ciach/src/cli/ci.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('CiRunner.detect', () {
    test('is null outside CI', () {
      expect(CiRunner.detect(const {}), isNull);
      expect(CiRunner.detect(const {'HOME': '/home/me'}), isNull);
    });

    test('recognizes each service by its own variable', () {
      for (final runner in CiRunner.values) {
        expect(CiRunner.detect({runner.variable: 'true'}), runner);
      }
      expect(
        CiRunner.detect(const {'JENKINS_URL': 'https://ci.example.com/'}),
        CiRunner.jenkins,
      );
      expect(
        CiRunner.detect(const {'TF_BUILD': 'True'}),
        CiRunner.azurePipelines,
      );
      // Codemagic sets CI too; its own variable names it.
      expect(
        CiRunner.detect(const {'CI': 'true', 'CM_BUILD_ID': 'a1b2c3'}),
        CiRunner.codemagic,
      );
    });

    test('names the service over the conventional CI', () {
      expect(
        CiRunner.detect(const {'CI': 'true', 'GITHUB_ACTIONS': 'true'}),
        CiRunner.githubActions,
      );
      expect(CiRunner.detect(const {'CI': '1'}), CiRunner.other);
    });

    test('an empty, false or 0 variable is unset', () {
      for (final value in ['', ' ', 'false', 'FALSE', '0']) {
        expect(CiRunner.detect({'CI': value}), isNull, reason: "'$value'");
        expect(
          CiRunner.detect({'GITHUB_ACTIONS': value}),
          isNull,
          reason: "'$value'",
        );
      }
      // …unless another one says otherwise.
      expect(
        CiRunner.detect(const {'GITHUB_ACTIONS': 'false', 'CI': 'true'}),
        CiRunner.other,
      );
    });
  });

  test('the defaults are the same everywhere, bar the format', () {
    for (final runner in CiRunner.values) {
      final defaults = runner.defaults;
      expect(defaults.setExitIfChanged, isTrue, reason: runner.label);
      expect(defaults.verbose, isTrue, reason: runner.label);
      expect(defaults.showProgress, isFalse, reason: runner.label);
      expect(defaults.format, switch (runner) {
        .githubActions => 'github',
        .azurePipelines => 'azure',
        .teamCity => 'teamcity',
        _ => isNull,
      }, reason: runner.label);
    }
  });

  test(
    '`checkoutVariable` names the checkout variable of each service that sets one',
    () {
      expect(
        {
          for (final runner in CiRunner.values)
            runner: ?runner.checkoutVariable,
        },
        {
          CiRunner.githubActions: 'GITHUB_WORKSPACE',
          CiRunner.gitlab: 'CI_PROJECT_DIR',
          CiRunner.azurePipelines: 'BUILD_SOURCESDIRECTORY',
        },
      );
    },
  );

  group('checkoutRoot', () {
    late String tmp;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ciach_checkout').path;
      addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    });

    String dir(String path) =>
        (Directory(p.join(tmp, path))..createSync(recursive: true)).path;
    void gitFile(String path) =>
        File(p.join(dir(path), '.git')).writeAsStringSync('gitdir: x');

    test('is unknown without a checkout, or outside it', () {
      expect(checkoutRoot(dir('repo/pkg'), checkoutDir: null), isNull);
      expect(checkoutRoot(dir('repo/pkg'), checkoutDir: ''), isNull);
      expect(checkoutRoot(dir('other'), checkoutDir: dir('repo')), isNull);
    });

    test('is the checkout of a plain clone', () {
      dir('repo/.git');
      expect(
        checkoutRoot(dir('repo/pkg'), checkoutDir: dir('repo')),
        dir('repo'),
      );
    });

    test('is the superproject, not a submodule in it', () {
      dir('repo/.git');
      gitFile('repo/sub');
      expect(
        checkoutRoot(dir('repo/sub/pkg'), checkoutDir: dir('repo')),
        dir('repo'),
      );
    });

    test('is the clone in a subdirectory of the checkout', () {
      // actions/checkout with `path:`, or one of several Azure repositories.
      dir('workspace/repo/.git');
      expect(
        checkoutRoot(dir('workspace/repo/pkg'), checkoutDir: dir('workspace')),
        dir('workspace/repo'),
      );
    });

    test('is the checkout when there is no repository', () {
      expect(
        checkoutRoot(dir('workspace/pkg'), checkoutDir: dir('workspace')),
        dir('workspace'),
      );
    });

    test('stops at the checkout', () {
      dir('.git');
      expect(
        checkoutRoot(dir('workspace/pkg'), checkoutDir: dir('workspace')),
        dir('workspace'),
      );
    });
  });
}
