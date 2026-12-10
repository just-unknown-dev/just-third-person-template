// The game headless: it boots without a GPU on real Jolt physics, its
// controls have what the kit reads, the player walks on the touch stick and
// takes a coin, its animator runs, crouches (the player's body lowered) and
// jumps (after its wind-up) with it, it punches a chain on the touch
// buttons, standing still, each blow told — the 3-D shapes are solid — and
// it boots on the fake physics too.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_physics_engine/testing.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/third_person_game.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ThirdPersonGame> boot({Physics3DEngine? physics}) async {
    final game = await ThirdPersonGame.start(physics: physics, run: false);
    addTearDown(game.dispose);
    return game;
  }

  void step(ThirdPersonGame game, {int frames = 60}) {
    for (var i = 0; i < frames; i++) {
      game.engine.input.update(1 / 60);
      game.engine.world.update(1 / 60);
    }
  }

  Entity playerOf(ThirdPersonGame game) => game.engine.world.findEntityByName('Player')!;
  Vector3 at(ThirdPersonGame game) => playerOf(game).getComponent<TransformComponent>()!.position;

  test('it boots without a GPU, on Jolt, and the player stands on the ground', () async {
    final game = await boot();
    expect(game.unsupportedReason, isNotNull, reason: 'no Flutter GPU in a plain test');
    expect(game.totalCoins, 7);
    expect(game.camera, isNotNull);
    expect(game.engine.physics3D!.engine, isA<JoltPhysicsEngine>());
    step(game);
    expect(playerOf(game).getComponent<CharacterBody3DComponent>()!.isGrounded, isTrue);
    expect(at(game).y, closeTo(0, 0.05));
  });

  test('the controls have every action the kit and the camera read', () async {
    final asset = await ThirdPersonGame.loadControls(rootBundle);
    for (final name in ['move', 'jump', 'sprint', 'crouch', 'punch', 'kick', 'dodge', 'zoom', LookActions.pointer, LookActions.stick]) {
      expect(asset.findAction('player/$name'), isNotNull, reason: name);
    }
  });

  test('the touch stick walks the player forward, and it takes the coin it meets', () async {
    final game = await boot();
    // The shared actions: every device, the on-screen stick included.
    playerOf(game).getComponent<InputComponent>()!.playerIndex = -1;
    step(game, frames: 20);
    game.engine.input.onScreen.setStick('moveStick', const Offset(0, -1));
    final z = at(game).z;
    // Walking, 2 m/s: the first coin, 4 m ahead, well within three seconds.
    step(game, frames: 180);
    expect(at(game).z, greaterThan(z + 3), reason: 'forward is +Z with the camera behind');
    expect(game.coins.value, greaterThanOrEqualTo(1), reason: 'the first coin is on the way');
  });

  test("the player's animator goes with it: walking, running, crouching, jumping and landing", () async {
    final game = await boot();
    final player = playerOf(game)..getComponent<InputComponent>()!.playerIndex = -1;
    final control = player.getComponent<ThirdPersonControllerComponent>()!;
    final body = player.getComponent<CharacterBody3DComponent>()!;
    final animator = player.getComponent<AnimatorComponent>()!;
    final clips = player.getComponent<AnimationPlayerComponent>()!;
    final screen = game.engine.input.onScreen;
    // On the ground, and the graph loaded from the bundle.
    for (var i = 0; i < 200 && (animator.currentState.isEmpty || !control.isGrounded); i++) {
      step(game, frames: 1);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    step(game, frames: 10);
    expect(animator.currentState, 'Move');
    expect(clips.blendWeights.first, 1, reason: 'standing: idle');

    screen.setStick('moveStick', const Offset(0, -1));
    step(game, frames: 30);
    expect(control.planarSpeed, closeTo(control.walkSpeed, 0.01));
    expect(animator.currentState, 'Move');
    expect(clips.blendClips[2], 'walk');
    expect(clips.blendWeights[2], closeTo(1, 0.01), reason: 'walking with the walk');

    screen.setButton('sprint', true);
    step(game, frames: 30);
    expect(control.planarSpeed, closeTo(control.sprintSpeed, 0.01));
    expect(clips.blendClips.last, 'run');
    expect(clips.blendWeights.last, closeTo(1, 0.01), reason: 'sprinting with the run');
    screen.setButton('sprint', false);

    screen.setButton('crouch', true);
    step(game, frames: 30);
    expect(control.isCrouching, isTrue);
    expect(control.planarSpeed, closeTo(control.crouchSpeed, 0.01));
    expect(animator.currentState, 'Crouch');
    expect(clips.blendClips.last, 'walk');
    expect(body.effectiveHeight, control.crouchHeight, reason: 'its body lowered');
    expect(body.height, 1.8, reason: 'its saved height stays as authored');

    screen
      ..setButton('crouch', false)
      ..setStick('moveStick', Offset.zero);
    step(game, frames: 30);
    expect(animator.currentState, 'Move');
    expect(body.effectiveHeight, 1.8, reason: 'standing again');
    expect(body.heightOverride, isNull);

    // The jump starts with the press: its take-off dips and springs, off the
    // ground as the wind-up ends; it rises, falls over the top, and lands.
    expect(control.jumpDelay, closeTo(0.15, 1e-9), reason: "the scene's player winds up as its take-off crouches");
    screen.setButton('jump', true);
    step(game, frames: 1);
    screen.setButton('jump', false);
    expect(animator.currentState, 'Jump', reason: 'its take-off, on the ground');
    var frames = 1;
    for (; frames < 60 && control.isGrounded; frames++) {
      step(game, frames: 1);
    }
    expect(frames, closeTo(control.jumpDelay * 60, 2), reason: 'off the ground as the wind-up ends');
    step(game, frames: 2);
    expect(animator.currentState, 'Rise');
    for (var i = 0; i < 120 && animator.currentState == 'Rise'; i++) {
      step(game, frames: 1);
    }
    expect(animator.currentState, 'Fall', reason: 'over the top');
    expect(control.isGrounded, isFalse);
    for (var i = 0; i < 120 && !control.isGrounded; i++) {
      step(game, frames: 1);
    }
    step(game, frames: 1);
    expect(control.isGrounded, isTrue, reason: 'down again');
    expect(animator.currentState, 'Land', reason: 'down standing still');
    step(game, frames: 90);
    expect(animator.currentState, 'Move');
  });

  test('the touch buttons punch a chain, the player standing still, each blow told; then a kick', () async {
    final game = await boot();
    final player = playerOf(game)..getComponent<InputComponent>()!.playerIndex = -1;
    final combat = player.getComponent<ThirdPersonCombatComponent>()!;
    final animator = player.getComponent<AnimatorComponent>()!;
    final screen = game.engine.input.onScreen;
    final hits = <String>[];
    game.engine.world.events.on<StrikeHit3DEvent>((e) => hits.add(e.strike.name));
    void tap(String button) {
      screen.setButton(button, true);
      step(game, frames: 1);
      screen.setButton(button, false);
    }

    // On the ground, the graph and the combos loaded from the bundle.
    final combatSystem = game.engine.world.systems.whereType<ThirdPersonCombatSystem>().single;
    for (var i = 0; i < 200 && (animator.currentState.isEmpty || combatSystem.combosAt(combat.combosPath) == null); i++) {
      step(game, frames: 1);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    step(game, frames: 20);
    expect(animator.currentState, 'Move');

    // Its chains, from the combo set beside its model.
    final chains = combatSystem.combosAt(combat.combosPath)!.chains;
    final punches = chains[combat.punchChain]!, kick = chains[combat.kickChain]!.first;

    // Running, then a punch: it stops where it is.
    screen.setStick('moveStick', const Offset(0, -1));
    step(game, frames: 20);
    tap('punch');
    screen.setStick('moveStick', Offset.zero);
    expect(combat.strike?.name, punches.first);
    step(game, frames: 2);
    final standing = at(game).z;
    expect(animator.currentState, punches.first);

    // Each next punch pressed in the last one's window.
    for (final name in punches.take(punches.length - 1)) {
      final window = combat.strike!.comboWindow!;
      while (combat.strike?.name == name && combat.strikeTime < (window.open + window.close) / 2) {
        step(game, frames: 1);
      }
      tap('punch');
      while (combat.strike?.name == name) {
        step(game, frames: 1);
      }
    }
    expect(animator.currentState, punches.last);
    while (combat.isStriking) {
      step(game, frames: 1);
    }
    step(game, frames: 1);
    expect(hits, punches);
    expect(at(game).z, closeTo(standing, 0.05), reason: 'still while it struck');
    expect(animator.currentState, 'Guard');

    // A kick from the guard; moving drops the guard after it.
    tap('kick');
    expect(combat.strike?.name, kick);
    while (combat.isStriking) {
      step(game, frames: 1);
    }
    expect(hits.last, kick);
    screen.setStick('moveStick', const Offset(0, -1));
    step(game, frames: 2);
    expect(combat.inCombat, isFalse);
    step(game, frames: 20);
    expect(animator.currentState, 'Move');
  });

  test('the shape garden is solid: every shape a body, the cube and the ball at rest on the ground', () async {
    final game = await boot();
    step(game, frames: 120);
    final world = game.engine.world;
    final physics = world.systems.whereType<Physics3DSystem>().single;
    for (final name in ['Ramp', 'Stairs', 'Arch', 'Pillar', 'Hexagon', 'Push Cube', 'Ball']) {
      expect(physics.bodyOf(world.findEntityByName(name)!), isNot(0), reason: '$name has a body');
    }
    double y(String name) => world.findEntityByName(name)!.getComponent<TransformComponent>()!.position.y;
    expect(y('Push Cube'), closeTo(-0.4, 0.05));
    expect(y('Ball'), closeTo(-0.35, 0.05));
  });

  test('it boots on the fake physics as well', () async {
    final game = await boot(physics: FakePhysics3DEngine());
    step(game, frames: 10);
    expect(game.engine.world.query([ThirdPersonControllerComponent]), hasLength(1));
  });
}
