import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lets_get_it_done/version.dart';

void main() {
  test('Settings shows the same version as pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*([\d.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(appVersion, version);
  });
}
