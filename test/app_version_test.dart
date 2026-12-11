import 'dart:io';

import 'package:bluepills/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('appVersion matches the version in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);

    expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
    expect(
      appVersion,
      match!.group(1),
      reason: 'Update lib/app_version.dart when bumping pubspec.yaml',
    );
  });
}
