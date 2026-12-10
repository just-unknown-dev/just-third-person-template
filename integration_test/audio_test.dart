// The game's sound on the real audio plugin, in a real window:
//   flutter test integration_test/audio_test.dart -d windows
// The level's loops play from the start (orb, lift, coins, wind, music),
// the listener follows the player, walking makes steps, and the coin it takes
// rings and stops sparkling. (What it sounds like is for ears: run the game.)
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_third_person_template/game/game_audio.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_third_person_template/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the level sounds, and the play makes its sounds', (tester) async {
    final game = (await tester.runAsync(() => ThirdPersonGame.start()))!;
    final audio = game.engine.audio;
    expect(audio.isInitialized, isTrue, reason: 'the audio plugin started');
    final world = game.engine.world;

    await tester.pumpWidget(ThirdPersonApp(game: game));
    // A moment for the sounds to load and start.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 16)));
      await tester.pump(const Duration(milliseconds: 16));
    }

    String? handleOf(String name) => world.findEntityByName(name)?.getComponent<AudioSourceComponent>()?.handle as String?;
    for (final name in ['Orb', 'Lift', 'Ambience', 'Coin 1', 'Coin 7']) {
      final handle = handleOf(name);
      expect(handle, isNotNull, reason: '$name plays');
      expect(audio.isSfxPlaying(handle!), isTrue, reason: '$name still plays');
    }
    final music = world.findEntityByName('Music')!.getComponent<AudioStreamComponent>()!;
    expect(music.isPlaying, isTrue, reason: 'the music streams');
    int sparkles() => audio.debugActiveSfx.values.where((path) => path.endsWith('coin_sparkle.wav')).length;
    expect(sparkles(), 7);

    // Walk forward, onto the first coin.
    final playerEntity = world.findEntityByName('Player')!;
    playerEntity.getComponent<InputComponent>()!.playerIndex = -1;
    game.engine.input.onScreen.setStick('moveStick', const Offset(0, -1));
    final heard = <String>{};
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
      await tester.pump(const Duration(milliseconds: 16));
      heard.addAll(audio.debugActiveSfx.values);
    }
    game.engine.input.onScreen.setStick('moveStick', Offset.zero);

    final at = playerEntity.getComponent<TransformComponent>()!.position;
    final ears = audio.listener.position;
    // ignore: avoid_print
    print('AUDIO heard ${heard.length} sounds: ${heard.map((p) => p.split('/').last).toList()..sort()}; '
        'coins ${game.coins.value}, sparkles ${sparkles()}, player (${at.x.toStringAsFixed(2)}, ${at.z.toStringAsFixed(2)}), '
        'ears (${ears.x.toStringAsFixed(2)}, ${ears.z.toStringAsFixed(2)})');
    expect(heard.any(GameSounds.footsteps.contains), isTrue, reason: 'steps');
    expect(game.coins.value, greaterThanOrEqualTo(1));
    expect(heard, contains(GameSounds.coin));
    expect(sparkles(), 7 - game.coins.value, reason: 'a coin taken stops sparkling');
    expect([ears.x, ears.z], [closeTo(at.x, 0.5), closeTo(at.z, 0.5)], reason: 'heard from the player');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(game.dispose);
  });
}
