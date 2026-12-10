// lib/main_editor.dart outside a debug build is the game, and nothing else.
//
// A profile or release build of the editor's entry point must not carry the
// editor. main is one constant `if (kDebugMode) ... else ...`: the compiler
// keeps only the branch it takes, so in a release build the editor's
// start-up is not compiled in at all. (An `if (!kDebugMode) { ...; return; }`
// at the top is not enough: code after the return is still compiled in,
// and with it whatever it reaches.) Anything added to main outside that
// `if` would ship; this keeps main that shape.
//
// `flutter test` runs in debug, so the release side cannot run here:
// tool/check_release_build.dart checks a real release build of the file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('main is the game outside a debug build, and nothing else', () {
    final source = File('lib/main_editor.dart').readAsStringSync();
    final body = RegExp(r'Future<void> main\(\) async \{\s*([\s\S]*?)\n\}')
        .firstMatch(source)
        ?.group(1);
    expect(body, isNotNull, reason: 'main is where it was');

    final statements = body!
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('//'))
        .toList();
    expect(statements, [
      'WidgetsFlutterBinding.ensureInitialized();',
      'if (kDebugMode) {',
      'await _runEditor();',
      '} else {',
      'runApp(const ThirdPersonApp());',
      '}',
    ]);
  });
}
