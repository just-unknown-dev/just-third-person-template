// A third-person 3D game on just_game_engine: run, jump and collect coins
// across steps, a lift and an island — the shipped entry point.
//
// Deliberately does NOT import just_game_engine_editor. The editor is a
// developer tool; keeping it out of this file's import graph is what
// guarantees none of it can reach a release build
// (test/release_imports_test.dart checks). To author levels instead, run
// the other entry point:
//
//     flutter run -t lib/main_editor.dart -d windows
//
// 3D draws with Flutter GPU, switched on in each platform's runner
// (windows/runner/main.cpp, linux/runner/my_application.cc, the Android
// manifest, the iOS and macOS Info.plists). Where it can't run — the web
// for now, a phone without Vulkan — the game shows why instead.
import 'dart:async';

import 'package:flutter/material.dart';

import 'game/game_view.dart';
import 'game/third_person_game.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ThirdPersonApp());
}

/// The app around the game.
class ThirdPersonApp extends StatefulWidget {
  /// The app showing [game] — or, when it is null, starting the game
  /// itself ([ThirdPersonGame.start]) and showing it once it runs.
  const ThirdPersonApp({super.key, this.game});

  /// A game already running, shown as it is: the caller started it and
  /// disposes it (tests, the editor). Null to start one here.
  final ThirdPersonGame? game;

  @override
  State<ThirdPersonApp> createState() => _ThirdPersonAppState();
}

class _ThirdPersonAppState extends State<ThirdPersonApp> {
  /// The game this app started, which it disposes; null when it was given
  /// one, or before it is running.
  ThirdPersonGame? _started;
  bool _disposed = false;

  ThirdPersonGame? get _game => widget.game ?? _started;

  @override
  void initState() {
    super.initState();
    if (widget.game == null) unawaited(_start());
  }

  Future<void> _start() async {
    final game = await ThirdPersonGame.start();
    if (_disposed) {
      await game.dispose();
      return;
    }
    setState(() => _started = game);
  }

  @override
  void dispose() {
    _disposed = true;
    final started = _started;
    if (started != null) unawaited(started.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    final reason = game?.unsupportedReason;
    return MaterialApp(
      title: 'Third Person',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF7E57C2), brightness: Brightness.dark),
      home: Scaffold(
        body: game == null
            ? const _Loading()
            : reason == null
            ? GameView(game: game)
            : FallbackScreen(reason: reason),
      ),
    );
  }
}

/// Shown while the game starts: the engine, the controls and the level.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0xFF15181D),
    child: Center(child: CircularProgressIndicator()),
  );
}
