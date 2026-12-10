// A third-person 3D game on just_game_engine — the authoring entry point.
//
// Run this instead of lib/main.dart to design levels:
//
//     flutter run -t lib/main_editor.dart -d windows
//
// Desktop only, by design: scenes are saved through dart:io into
// assets/scenes/ relative to Directory.current, so this has to be launched
// from the project root on a platform with a filesystem. On a phone, a
// tablet or the web the app has only its bundled, read-only copies of the
// assets, so there it says so and offers the game instead.
//
// Saved levels are plain JSON. lib/main.dart loads the same files through the
// engine — there is no code generation and no step between saving here and
// the level shipping. The editor opens with no scene: open
// assets/scenes/level_01 from its start card or Scenes panel (it reopens
// the last scene by itself after that).
//
// The editor never ships. Outside a debug build — a profile or release build
// of *this* file — main runs the game exactly as lib/main.dart does, before
// anything below is touched, so the compiler drops the editor as dead code.
//
// Hot reload (r) picks up edits to the editor's modules, the game's
// components and new systems: lib/editor/editor_wiring.dart is what the
// editor runs again after each reload. Hot restart (R) for the rest — see
// that file.
//
// Controls (Ctrl below is Cmd on macOS):
//   F1               hide / show the editor (it opens on launch)
//   Ctrl+Z / Ctrl+Y  undo / redo        Ctrl+D  duplicate    Del  delete
//   Ctrl+S           save the scene     F  frame the selection

// The editor packages are dev_dependencies, so they stay out of a release
// build's plugins; only this developer entry point imports them.
// ignore_for_file: depend_on_referenced_packages

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';

import 'editor/editor_wiring.dart';
import 'game/third_person_game.dart';
import 'main.dart' show ThirdPersonApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A profile or release build of this file is the game, as lib/main.dart
  // runs it. kDebugMode is a compile-time constant, so the compiler keeps
  // only the branch taken and _runEditor is not even compiled in: an early
  // `return` would not do — code after it still is.
  // test/main_editor_release_gate_test.dart keeps main this shape, and
  // tool/check_release_build.dart checks a release build of it.
  if (kDebugMode) {
    await _runEditor();
  } else {
    runApp(const ThirdPersonApp());
  }
}

/// The editor over the game: debug builds only.
Future<void> _runEditor() async {
  // Nothing to edit here: no project files on disk to list or save into.
  if (!JustGameEditorPlugin.supportsPlatform) {
    runApp(const EditorNeedsDesktop());
    return;
  }

  // The same boot the game uses, so the editor edits the world the game
  // runs — but with no level loaded (the editor opens scenes itself) and
  // not started yet (the editor attaches first).
  final game = await ThirdPersonGame.start(level: null, run: false);
  final engine = game.engine;

  final plugin = await JustGameEditorPlugin.register(
    engine: engine,
    // The Asset Store and every module the installed store items bring —
    // see EditorWiring.modules. Your own game's module goes there too.
    modules: EditorWiring.modules(),
    // After each hot reload: the extensions, systems and modules again,
    // from the code as it now is.
    onReassemble: (plugin) => EditorWiring.wire(engine, plugin),
  );

  engine.start();

  runApp(EditorApp(engine: engine, plugin: plugin));
}

/// Hosts the game with the editor overlay on top.
class EditorApp extends StatelessWidget {
  const EditorApp({super.key, required this.engine, required this.plugin});

  /// The running engine.
  final Engine engine;

  /// The editor plugin, or null where the editor cannot run.
  final JustGameEditorPlugin? plugin;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Third Person — Editor',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF15181D),
        body: JustGameEngineEditor(
          engine: engine,
          plugin: plugin,
          showTerminal: true,
        ),
      ),
    );
  }
}

/// Shown in place of the editor where it cannot run — a phone, a tablet,
/// the web: why, how to run it, and the game to play meanwhile.
class EditorNeedsDesktop extends StatefulWidget {
  const EditorNeedsDesktop({super.key});

  @override
  State<EditorNeedsDesktop> createState() => _EditorNeedsDesktopState();
}

class _EditorNeedsDesktopState extends State<EditorNeedsDesktop> {
  bool _playing = false;

  static const _text = TextStyle(
    color: Color(0xFFC9CCDA),
    fontSize: 14,
    height: 1.45,
  );

  @override
  Widget build(BuildContext context) {
    // The game as lib/main.dart runs it.
    if (_playing) return const ThirdPersonApp();
    return MaterialApp(
      title: 'Third Person — Editor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: const Color(0xFF15181D),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.desktop_windows_outlined,
                      size: 40,
                      color: Color(0xFF9575CD),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'The editor runs on a desktop',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "It reads and saves the project's own files: the "
                      'scenes in assets/scenes/, the models in '
                      'assets/models/ and the rest. On this device the app '
                      'has only the copies packed into it, and those are '
                      'read-only.',
                      style: _text,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Run it on Windows, macOS or Linux, from the project '
                      'folder:',
                      style: _text,
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D0F13),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const SelectableText(
                        'flutter run -t lib/main_editor.dart -d windows',
                        style: TextStyle(
                          color: Colors.white,
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'To try the game on this device, run lib/main.dart, '
                      'or play it here.',
                      style: _text,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => setState(() => _playing = true),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play the game'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
