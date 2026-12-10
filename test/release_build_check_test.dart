// The release-build check (tool/check_release_build.dart) itself: what it
// looks for still exists, and it tells a clean build from one the editor
// reached. The check of a real build is run by hand after building; see the
// tool's header.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_core_cli/project.dart' show PackageConfig;

import '../tool/check_release_build.dart';

/// Where pub put [package]: the packages are linked checkouts here, not
/// folders of this project.
String _root(String package) {
  final resolved = PackageConfig.read(Directory.current.path)?.packages;
  final root = resolved?[package]?.rootPath;
  if (root == null) throw StateError('$package is not resolved: pub get');
  return root;
}

/// Every Dart file under [path] (a folder or a file), read.
Iterable<String> _sources(String path) sync* {
  if (File(path).existsSync()) {
    yield File(path).readAsStringSync();
    return;
  }
  for (final f in Directory(path).listSync(recursive: true)) {
    if (f is File && f.path.endsWith('.dart')) yield f.readAsStringSync();
  }
}

/// Every Dart source of the editor and of the editor parts of the kits,
/// read once.
final _editorSources = [
  // The editor packages and the editor tools, whole.
  for (final pkg in [
    'just_game_engine_editor',
    'just_editor_core',
    'just_animator_editor',
    'just_rig_editor',
  ])
    ..._sources('${_root(pkg)}/lib'),
  // The kit with an editor part: just that part.
  for (final pkg in ['just_third_person_kit', 'just_world_builder_kit']) ...[
    ..._sources('${_root(pkg)}/lib/src/editor'),
    ..._sources('${_root(pkg)}/lib/editor.dart'),
  ],
].join('\n');

/// The editor's own strings that belong to editor tools this game has not
/// installed (the Sprite Studio, the Input Actions editor): the check looks
/// for them in every game, and none can be in this one's sources.
const _notInstalled = {'sprite_studio.open', 'input_editor.open'};

void main() {
  group('what it looks for', () {
    test('each class it names is still declared in an editor package', () {
      expect(
        editorClassNames,
        containsAll(['ThirdPersonModule', 'WorldBuilderModule']),
      );
      for (final name in editorClassNames) {
        expect(
          RegExp(r'\bclass ' + name + r'\b').hasMatch(_editorSources),
          isTrue,
          reason: '$name: rename it here too, or the check finds nothing',
        );
      }
    });

    test('each string it names is still in an editor package', () {
      final installed = [
        for (final s in editorStrings)
          if (!_notInstalled.contains(s)) s,
      ];
      expect(installed, isNotEmpty);
      for (final s in installed) {
        expect(
          _editorSources.contains("'$s'"),
          isTrue,
          reason: '"$s": change it here too, or the check finds nothing',
        );
      }
    });

    test('the game marker is in the game', () {
      expect(gameMarker, 'Third Person');
      expect(File('lib/main.dart').readAsStringSync(), contains(gameMarker));
    });
  });

  group('reading a build', () {
    test('finds editor names; only string literals on the web', () {
      const code = 'xx Runtime editor initialized. xx ThirdPersonModule xx';
      expect(editorMarkersIn(code, classNames: true), [
        'Runtime editor initialized.',
        'ThirdPersonModule',
      ]);
      expect(editorMarkersIn(code, classNames: false), [
        'Runtime editor initialized.',
      ]);
      expect(
        editorMarkersIn('ThirdPersonControllerComponent MaterialApp', classNames: true),
        isEmpty,
      );
    });

    test('tells an obfuscated snapshot', () {
      expect(looksObfuscated('a MaterialApp b'), isFalse);
      expect(looksObfuscated('a xQ3 b'), isTrue);
    });

    test('reads the plugins a CMake build links', () {
      const cmake = '''
list(APPEND FLUTTER_PLUGIN_LIST
  just_audio_engine
  just_inputs
)

list(APPEND FLUTTER_FFI_PLUGIN_LIST
  jni
)
''';
      expect(linkedPlugins(cmake), {
        'just_audio_engine',
        'just_inputs',
        'jni',
      });
    });

    test("does not take the game's own plugins for the editor's", () {
      // The editor's packages bring no native plugin of their own here;
      // the ones the game links are the game's, and must stay.
      final devOnly = devOnlyPlugins(Directory.current, 'windows');
      expect(devOnly, isNot(contains('just_inputs')));
      expect(devOnly, isNot(contains('just_gamepads')));
      expect(devOnly, isNot(contains('just_audio_engine')));
    });
  });

  group('a web build', () {
    late Directory root;
    setUp(() {
      root = Directory.systemTemp.createTempSync('release_check');
      Directory('${root.path}/build/web').createSync(recursive: true);
    });
    tearDown(() => root.deleteSync(recursive: true));

    void build(String js) =>
        File('${root.path}/build/web/main.dart.js').writeAsStringSync(js);

    test('without the editor passes', () {
      build('a("$gameMarker");b()');
      expect(checkReleaseBuild(root, 'web').ok, isTrue);
    });

    test('with the editor fails, naming what it found', () {
      build('a("$gameMarker");b("Just Runtime Editor")');
      final report = checkReleaseBuild(root, 'web');
      expect(report.ok, isFalse);
      expect(report.errors.single, contains('Just Runtime Editor'));
    });

    test('that is not this app is refused', () {
      build('a("another game")');
      expect(
        checkReleaseBuild(root, 'web').errors.single,
        contains(gameMarker),
      );
    });

    test('missing is refused, saying how to make one', () {
      root.deleteSync(recursive: true);
      root.createSync();
      expect(
        checkReleaseBuild(root, 'web').errors.single,
        contains('flutter build web --release'),
      );
    });
  });
}
