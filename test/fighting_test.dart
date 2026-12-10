// Dodging and taking blows in the game, headless on Jolt, on the touch
// controls: the dodge button ducks and weaves on the spot, the player held —
// no moving, striking or jumping — then in its guard; with the stick pulled
// back it hops back the travel the build took out of its clip, still facing
// the way it did. An enemy's blow that comes home makes it flinch — pushed
// back, turned to who hit it, its strike cut short, no striking till it
// recovers — unless it is dodging or off the ground. An enemy from its
// prefab, in reach, lands its blows on a player standing there, and misses
// one dodging.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/game_components.dart';
import 'package:just_third_person_template/game/third_person_game.dart';

const _combos = 'assets/models/player.combos.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ThirdPersonGame game;
  late Entity player;
  late ThirdPersonControllerComponent control;
  late ThirdPersonCombatComponent combat;
  late AnimatorComponent animator;
  late PlayerDefense3DSystem defense;
  late List<PlayerHurt3DEvent> hurt;

  World world() => game.engine.world;
  OnScreenDevice screen() => game.engine.input.onScreen;
  Vector3 at() => player.getComponent<TransformComponent>()!.position;

  void step([int frames = 1]) {
    for (var i = 0; i < frames; i++) {
      game.engine.input.update(1 / 60);
      world().update(1 / 60);
    }
  }

  /// A touch button pressed for a step, and let go.
  void tap(String button) {
    screen().setButton(button, true);
    step();
    screen().setButton(button, false);
  }

  setUp(() async {
    game = await ThirdPersonGame.start(run: false);
    addTearDown(game.dispose);
    player = world().findEntityByName('Player')!;
    // The shared actions: every device, the on-screen buttons included.
    player.getComponent<InputComponent>()!.playerIndex = -1;
    control = player.getComponent<ThirdPersonControllerComponent>()!;
    combat = player.getComponent<ThirdPersonCombatComponent>()!;
    animator = player.getComponent<AnimatorComponent>()!;
    defense = world().getSystem<PlayerDefense3DSystem>()!;
    hurt = [];
    world().events.on<PlayerHurt3DEvent>(hurt.add);
    // On the ground, its graph and its strikes loaded from the bundle.
    final combats = world().getSystem<ThirdPersonCombatSystem>()!;
    for (var i = 0; i < 300 && (animator.currentState.isEmpty || !control.isGrounded || combats.combosAt(_combos) == null); i++) {
      step();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    step(10);
    expect(animator.currentState, 'Move');
  });

  /// An enemy's blow coming home on the player from [from].
  void blowFrom(Vector3 from) {
    final striker = world().createEntityWithComponents([TransformComponent(position: from)], name: 'Striker');
    world().events.fire(EnemyBlow3DEvent(striker, player, ComboSet.parse(File(_combos).readAsStringSync()).strikes['punch_1']!));
  }

  test('the dodge button ducks and weaves on the spot, the player held, then its guard', () {
    final start = Vector3.copy(at());
    tap('dodge');
    expect(defense.moveOf(player), FightMoves.weave);
    expect(defense.isDodging(player), isTrue);
    expect(animator.parameters['dodging'], isTrue);
    step(3);
    expect(animator.currentState, 'Dodge');

    // Held: the stick, a punch and a jump do nothing.
    screen().setStick('moveStick', const Offset(0, -1));
    tap('punch');
    tap('jump');
    step(30);
    expect((at() - start)..y = 0, predicate<Vector3>((d) => d.length < 0.02), reason: 'on the spot');
    expect(combat.isStriking, isFalse);
    expect(control.isJumping, isFalse);
    screen().setStick('moveStick', Offset.zero);

    // Over after its hold: its guard.
    var frames = 36;
    for (; frames < 120 && defense.isDodging(player); frames++) {
      step();
    }
    expect(frames / 60, closeTo(FightMoves.weave.hold, 0.05));
    expect(animator.parameters['dodging'], isFalse);
    step(20);
    expect(animator.currentState, 'Guard');
    expect(combat.inCombat, isTrue);
  });

  test('with the stick pulled back it hops back its travel, still facing the way it did', () {
    // Facing ahead (+Z, the camera behind), standing.
    screen().setStick('moveStick', const Offset(0, -1));
    step(20);
    screen().setStick('moveStick', Offset.zero);
    step(40);
    final facing = control.facing;
    expect(facing, closeTo(0, 0.05));
    final start = Vector3.copy(at());

    // Pulled back, toward the camera: the hop.
    screen().setStick('moveStick', const Offset(0, 1));
    tap('dodge');
    screen().setStick('moveStick', Offset.zero);
    expect(defense.moveOf(player), FightMoves.hopBack);
    step(3);
    expect(animator.currentState, 'DodgeBack');
    for (var i = 0; i < 180 && defense.isDodging(player); i++) {
      step();
    }
    expect(defense.isDodging(player), isFalse);
    expect(start.z - at().z, closeTo(FightMoves.hopBack.travel, 0.1), reason: 'back the travel the clip took out');
    expect(at().x - start.x, closeTo(0, 0.05), reason: 'straight back');
    expect(control.facing, closeTo(facing, 1e-9), reason: 'facing the way it did');
    step(5);
    expect((at() - start).z, closeTo(-FightMoves.hopBack.travel, 0.1), reason: 'and stays there');
  });

  test("an enemy's blow makes it flinch: its strike cut short, pushed back, turned to the enemy; no strike till it recovers", () {
    tap('punch');
    step(5);
    expect(combat.isStriking, isTrue);
    final start = Vector3.copy(at());

    // From its right (+X).
    blowFrom(Vector3(start.x + 1.2, 0, start.z));
    expect(hurt, hasLength(1));
    expect(defense.isFlinching(player), isTrue);
    expect(combat.strike, isNull, reason: 'its strike cut short');
    expect(combat.inCombat, isTrue, reason: 'its guard up after');
    expect(animator.parameters['flinching'], isTrue);
    step(20);
    expect(animator.currentState, 'Hit');
    expect(start.x - at().x, closeTo(FightMoves.pushedAt(1), 0.03), reason: 'pushed away from the blow');
    expect(control.facing, closeTo(1.5708, 0.05), reason: 'turned to who hit it');

    tap('punch');
    expect(combat.isStriking, isFalse, reason: 'no striking while it flinches');
    for (var i = 0; i < 60 && defense.isFlinching(player); i++) {
      step();
    }
    expect(defense.isFlinching(player), isFalse);
    step(15);
    expect(animator.currentState, 'Guard');
    tap('punch');
    expect(combat.isStriking, isTrue, reason: 'recovered, it strikes again');
  });

  test("an enemy's blow misses it while it dodges, and in the air", () {
    tap('dodge');
    step(10);
    blowFrom(at() + Vector3(0, 0, 1.2));
    expect(hurt, isEmpty);
    expect(defense.isDodging(player), isTrue, reason: 'still dodging, not flinching');
    for (var i = 0; i < 120 && defense.isDodging(player); i++) {
      step();
    }

    tap('jump');
    for (var i = 0; i < 60 && control.isGrounded; i++) {
      step();
    }
    expect(control.isGrounded, isFalse);
    blowFrom(at() + Vector3(0, 0, 1.2));
    expect(hurt, isEmpty);
    expect(defense.moveOf(player), isNull);
  });

  test('an enemy in reach lands its blows on the player standing there, and misses it dodging', () async {
    // An enemy from its prefab, just ahead, facing the player; it never dodges.
    final prefab = jsonDecode(await rootBundle.loadString('assets/prefabs/enemy.prefab.json')) as Map<String, dynamic>;
    final enemy = world().createEntityWithComponents([
      for (final c in ((prefab['entities'] as List).single['components'] as List).cast<Map<String, dynamic>>())
        game.engine.context.definitions.decode(c)!,
    ], name: 'Enemy test');
    enemy.getComponent<TransformComponent>()!.position.setValues(at().x, 0, at().z + 1.2);
    final fighter = enemy.getComponent<Enemy3DComponent>()!..dodgeChance = 0;
    final enemies = world().getSystem<Enemy3DSystem>()!;
    for (var i = 0; i < 200 && enemies.combosAt(fighter.combosPath) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    // It strikes, and its blow lands: the player flinches.
    for (var i = 0; i < 60 * 3 && hurt.isEmpty; i++) {
      step();
    }
    expect(hurt, isNotEmpty);
    expect(hurt.first.by, enemy);
    expect(defense.isFlinching(player), isTrue);

    // On its feet again, it dodges as one of the enemy's strikes starts: that
    // blow misses.
    var seen = fighter.strike;
    var ready = false;
    for (var i = 0; i < 60 * 8 && !ready; i++) {
      step();
      final now = fighter.strike;
      ready = now != null && now != seen && defense.moveOf(player) == null;
      seen = now;
    }
    expect(ready, isTrue, reason: 'a strike starting, the player free to dodge');
    final strike = fighter.strike!;
    tap('dodge');
    expect(defense.isDodging(player), isTrue);
    final before = hurt.length;
    step((strike.hit * 60).ceil() + 5);
    expect(hurt, hasLength(before), reason: 'its blow missed the dodge');
  });
}
