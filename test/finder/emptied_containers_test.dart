@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:checks/checks.dart';
import 'package:ciach/ciach.dart';
import 'package:test/scaffolding.dart';

import '../support/checks.dart';
import '../support/package_config.dart';
import '../support/temp_dir.dart';

/// Classes, mixins and extensions whose members are all unused but that other
/// code still uses: the finder lists those that `--remove` leaves empty.
void main() {
  late Directory root;

  setUpAll(() {
    root = createTempDir();
    void write(String path, String contents) => root.write(path, contents);
    write('.dart_tool/package_config.json', packageConfig({'shapes': '.'}));
    write('pubspec.yaml', '''
name: shapes
environment: {sdk: ^3.13.0}
''');
    write('lib/shapes.dart', '''
mixin Painter {
  int paint() => 1;
}

class Tile with Painter {}

class Canvas {
  int paint() => 1;
  int erase() => 0;
}

extension Parsing on String {
  // Parses nothing.
  int paint() => 1;
}

extension type Wrapped(int value) {
  int doubled() => value * 2;
}

class Point(final int x) {
  int moved() => x + 1;
}

class Dead {
  int paint() => 1;
}
''');
    write('bin/main.dart', '''
import 'package:shapes/shapes.dart';

void main() {
  print([Tile() is Painter, Canvas().erase(), Wrapped(1).value, Point(1).x]);
}
''');
  });

  test('lists the containers --remove leaves empty', () async {
    final result = await Ciach(.new(rootPath: root.path)).run();

    check(result)
      ..unused.qualifiedNames.deepEquals([
        'Painter.paint',
        'Canvas.paint',
        'Parsing',
        'Wrapped.doubled',
        'Point.moved',
        'Dead',
      ])
      // Canvas keeps erase, and Wrapped and Point keep the fields their headers
      // declare. Dead is removed whole, and so is Parsing, which nothing names.
      ..emptiedContainers.deepEquals([
        (filePath: 'lib/shapes.dart', name: 'Painter'),
      ]);
  });
}
