import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine.dart' show GameWidget;
import 'package:just_game_engine/widgets.dart' show OnScreenControls;

import 'third_person_game.dart';

/// The game on screen: the 3D view, the coin count, and the mouse held for
/// looking while the game has it. The game asks for that on a click
/// (`engine.input.lockPointerOnClick`, set in [ThirdPersonGame.start], so
/// the editor's play-test holds it too), and Escape lets go.
class GameView extends StatelessWidget {
  /// Shows [game].
  const GameView({super.key, required this.game});

  /// The running game.
  final ThirdPersonGame game;

  @override
  Widget build(BuildContext context) {
    final engine = game.engine;
    // Where it isn't supported (anything but Windows for now) the mouse
    // still looks while a button is held.
    final lock = engine.input.pointerLock;
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) game.zoom(-event.scrollDelta.dy / 100);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          GameWidget(engine: engine),
          // Touch screens: the sticks and buttons the controls' asset
          // places (`onScreen`), moving and turning through the same
          // actions as the keys. Not drawn where there is no touch screen.
          OnScreenControls(input: engine.input),
          // Clear of a phone's status bar and notch.
          Positioned(
            left: 16 + MediaQuery.paddingOf(context).left,
            top: 16 + MediaQuery.paddingOf(context).top,
            child: ValueListenableBuilder<int>(
              valueListenable: game.coins,
              builder: (context, coins, _) => _Badge(
                icon: Icons.circle,
                text: coins >= game.totalCoins && game.totalCoins > 0
                    ? 'All ${game.totalCoins} coins!'
                    : '$coins / ${game.totalCoins}',
              ),
            ),
          ),
          if (lock.isSupported)
            Positioned(
              left: 16,
              bottom: 16,
              child: ValueListenableBuilder<bool>(
                valueListenable: lock.locked,
                builder: (context, locked, _) => Text(
                  locked
                      ? 'WASD move · Space jump · Shift run · J/K punch/kick · L dodge · R/F or wheel zoom · Esc lets the mouse go'
                      : 'Click to look around with the mouse',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFFFFC740)),
          const SizedBox(width: 8),
          Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ],
      ),
    ),
  );
}

/// Shown instead of the game where 3D can't be drawn: the web for now, a
/// device without Vulkan, Impeller off.
class FallbackScreen extends StatelessWidget {
  /// The screen, saying [reason].
  const FallbackScreen({super.key, required this.reason});

  /// Why there is no 3D.
  final String reason;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF15181D),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.view_in_ar_outlined, size: 48, color: Colors.white54),
            const SizedBox(height: 16),
            const Text(
              "This game needs 3D graphics this device can't show here.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(reason, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 13)),
          ],
        ),
      ),
    ),
  );
}
