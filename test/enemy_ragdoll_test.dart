// An enemy's ragdoll, on real Jolt physics and the player's model (no GPU
// needed: the null device loads it): the enemy prefab as the level places
// it. A blow of the player's landing within reach staggers it — it flinches,
// pushed back, its strike cut short — and the third in quick succession, or
// a chain's last strike, knocks it down: its ragdoll made from the model's
// humanoid bones, pushed away from the player, falling to the ground. It
// stops fighting while it lies, and gets up again where it fell and fights
// on. One hit as it runs at the player falls with the speed it ran at, not
// flung off (its systems keep its previous pose, which a ragdoll starts
// moving from). A strike the player starts near it, it may dodge, and the
// blow misses it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, rendererNullShaders;
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/game_components.dart';

const _model = 'assets/models/player.glb';
const _combos = 'assets/models/player.combos.json';

final _set = ComboSet.parse(File(_combos).readAsStringSync());

/// A world on Jolt with ground, the player at the start (able to strike),
/// and an enemy from its prefab at [start] (on the ground ahead, +Z), its
/// combo set loaded.
Future<({World world, Entity player, Entity enemy, void Function([int]) step})> _arena(Vector3 start) async {
  final graphics = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
  final engine = Engine(
    config: EngineConfig(
      services: [graphics, Physics3D()],
      extensions: [ThirdPersonKit.extension, GameComponents.extension],
    ),
  );
  addTearDown(engine.dispose);
  await engine.initialize();
  await graphics.models.load(_model);
  final world = engine.world;
  final enemies = Enemy3DSystem(loader: (path) => File(path).readAsString());
  world
    ..addSystem(AnimatorSystem())
    ..addSystem(KnockDown3DSystem())
    ..addSystem(enemies);
  void step([int frames = 1]) {
    for (var i = 0; i < frames; i++) {
      world.update(1 / 60);
    }
  }

  // The ground (its top at y = 0; +Y is down), and the player at the start.
  world.createEntityWithComponents([
    TransformComponent(),
    Collider3DComponent(size: Vector3(40, 1, 40), offset: Vector3(0, 0.5, 0)),
  ], name: 'Ground');
  final player = world.createEntityWithComponents([
    TransformComponent(),
    ThirdPersonCombatComponent(combosPath: _combos),
  ], name: 'Player');

  // The enemy, from its prefab.
  final prefab = jsonDecode(File('assets/prefabs/enemy.prefab.json').readAsStringSync()) as Map<String, dynamic>;
  final components = [
    for (final c in ((prefab['entities'] as List).single['components'] as List).cast<Map<String, dynamic>>())
      engine.context.definitions.decode(c)!,
  ];
  final enemy = world.createEntityWithComponents(components, name: 'Enemy');
  enemy.getComponent<TransformComponent>()!.position.setFrom(start);
  for (var i = 0; i < 200 && enemies.combosAt(_combos) == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return (world: world, player: player, enemy: enemy, step: step);
}

/// The player's [strike] (of its punch chain, or its kick chain), landing.
void _blow(World world, Entity player, String strike) {
  final chain = _set.chains.entries.firstWhere((c) => c.value.contains(strike));
  world.events.fire(StrikeHit3DEvent(player, _set.strikes[strike]!, chain.key, chain.value.indexOf(strike) + 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("a chain's last blow knocks an enemy down as a ragdoll; it lies still, gets up where it fell and fights on", () async {
    final (:world, :player, :enemy, :step) = await _arena(Vector3(0, 0, 1.2));
    final ragdoll = enemy.getComponent<Ragdoll3DComponent>()!;
    final fighter = enemy.getComponent<Enemy3DComponent>()!..dodgeChance = 0;
    final knock = enemy.getComponent<KnockDown3DComponent>()!;
    final at = enemy.getComponent<TransformComponent>()!.position;
    expect(knock.blowsToFall, 3, reason: 'the prefab: three blows in quick succession');
    step(30);
    expect(ragdoll.isLimp, isFalse);
    expect(fighter.strike, isNotNull, reason: 'the player in reach: it fights');
    final hit = Vector3.copy(at);

    _blow(world, player, 'punch_5');
    step();
    expect(ragdoll.isLimp, isTrue, reason: 'knocked down as a ragdoll at the first blow');
    step();
    expect(fighter.strike, isNull, reason: 'no fighting while it lies');
    expect(enemy.getComponent<AnimatorComponent>()!.parameters['planarSpeed'], 0.0);

    // It lies for its knock-down time, then gets up where it fell: pushed
    // a little way back from the player (+Z), on the ground.
    var lying = 1;
    for (; lying < 60 * 10 && ragdoll.isLimp; lying++) {
      step();
    }
    expect(ragdoll.isLimp, isFalse, reason: 'up again');
    expect(lying / 60, closeTo(knock.downSeconds, 0.1), reason: 'after lying its while');
    expect(at.z - hit.z, inInclusiveRange(0.2, 2.0), reason: 'knocked back from the player, not flung');
    expect(at.y, closeTo(0, 0.25), reason: 'on the ground');

    // And it comes back for more.
    for (var i = 0; i < 60 * 6 && fighter.strike == null; i++) {
      step();
    }
    expect(fighter.strike, isNotNull, reason: 'fighting again');
  });

  test('a blow staggers an enemy — it flinches, pushed back, its strike cut short — and the third in quick succession knocks it down', () async {
    final (:world, :player, :enemy, :step) = await _arena(Vector3(0, 0, 1.2));
    final ragdoll = enemy.getComponent<Ragdoll3DComponent>()!;
    final fighter = enemy.getComponent<Enemy3DComponent>()!..dodgeChance = 0;
    final knock = enemy.getComponent<KnockDown3DComponent>()!;
    final animator = enemy.getComponent<AnimatorComponent>()!;
    final at = enemy.getComponent<TransformComponent>()!.position;
    final staggers = <int>[];
    world.events.on<Staggered3DEvent>((e) => staggers.add(e.blows));
    step(20);
    expect(fighter.strike, isNotNull, reason: 'striking');
    final before = Vector3.copy(at);

    _blow(world, player, 'punch_1');
    expect(staggers, [1]);
    expect(fighter.isFlinching, isTrue);
    expect(fighter.strike, isNull, reason: 'its strike cut short');
    expect(animator.parameters['flinching'], isTrue);
    step(20);
    expect(ragdoll.isLimp, isFalse, reason: 'still on its feet');
    expect(at.z - before.z, closeTo(FightMoves.pushedAt(1), 0.02), reason: 'pushed away from the player');
    expect(fighter.strike, isNull, reason: 'no striking while it flinches');

    // The second blow staggers it again; the third, soon after, knocks it down.
    _blow(world, player, 'punch_2');
    expect(staggers, [1, 2]);
    expect(knock.blows, 2);
    step(20);
    expect(ragdoll.isLimp, isFalse);
    _blow(world, player, 'punch_3');
    expect(staggers, [1, 2], reason: 'not a stagger: its fall');
    step();
    expect(ragdoll.isLimp, isTrue, reason: 'the third in quick succession knocks it down');
    expect(fighter.isFlinching, isFalse);
    expect(knock.blows, 0);
  });

  test('blows far apart do not add up: each only staggers', () async {
    final (:world, :player, :enemy, :step) = await _arena(Vector3(0, 0, 1.2));
    final ragdoll = enemy.getComponent<Ragdoll3DComponent>()!;
    enemy.getComponent<Enemy3DComponent>()!.dodgeChance = 0;
    final staggers = <int>[];
    world.events.on<Staggered3DEvent>((e) => staggers.add(e.blows));
    for (var i = 0; i < 4; i++) {
      _blow(world, player, 'kick_1');
      step((KnockDown3DComponent.quickSuccession * 60).round() + 10);
    }
    expect(staggers, [1, 1, 1, 1]);
    expect(ragdoll.isLimp, isFalse);
  });

  test('hit as it runs at the player, it falls with the speed it ran at', () async {
    final (:world, :player, :enemy, :step) = await _arena(Vector3(0, 0, 6));
    final ragdoll = enemy.getComponent<Ragdoll3DComponent>()!;
    final fighter = enemy.getComponent<Enemy3DComponent>()!..dodgeChance = 0;
    final at = enemy.getComponent<TransformComponent>()!.position;
    // Running at the player from 6 m away, nearly there: in the reach of
    // its blows.
    for (var i = 0; i < 120 && at.z > 1.75; i++) {
      step();
    }
    expect(fighter.isChasing, isTrue);
    expect(fighter.strike, isNull, reason: 'still running');
    final hit = Vector3.copy(at);

    _blow(world, player, 'kick_5');
    var fell = false;
    for (var i = 0; i < 60 * 5 && (i < 2 || ragdoll.isLimp); i++) {
      step();
      fell |= ragdoll.isLimp;
    }
    expect(fell, isTrue, reason: "a chain's last blow knocks it down");
    expect(ragdoll.isLimp, isFalse, reason: 'down and up again');
    // Its run (-Z, 4 m/s) against the blow (+Z): it lands within a body's
    // length or two of where it was hit.
    expect(at.distanceTo(hit), lessThan(2.5), reason: 'fell where it was hit, not flung off');
    expect(at.y, closeTo(0, 0.25), reason: 'on the ground');
  });

  test('a strike the player starts near it, it dodges, and the blow misses it', () async {
    final (:world, :player, :enemy, :step) = await _arena(Vector3(0, 0, 1.2));
    final ragdoll = enemy.getComponent<Ragdoll3DComponent>()!;
    final fighter = enemy.getComponent<Enemy3DComponent>()!..dodgeChance = 1;
    final knock = enemy.getComponent<KnockDown3DComponent>()!;
    final animator = enemy.getComponent<AnimatorComponent>()!;
    final at = enemy.getComponent<TransformComponent>()!.position;
    final staggers = <int>[];
    world.events.on<Staggered3DEvent>((e) => staggers.add(e.blows));
    final start = Vector3.copy(at);

    // The player's jab starts.
    player.getComponent<ThirdPersonCombatComponent>()!
      ..strike = _set.strikes['punch_1']
      ..chain = 'punch_combo'
      ..step = 1;
    step();
    final move = fighter.move;
    expect(FightMoves.dodges, contains(move), reason: 'a duck and weave, or a hop back');
    expect(fighter.isDodging, isTrue);
    expect(fighter.strike, isNull, reason: 'dodging, not striking');
    expect(knock.evading, isTrue);
    expect(animator.parameters['dodging'], isTrue);

    // Its blow lands as the enemy dodges: a miss.
    step(20);
    _blow(world, player, 'punch_1');
    step();
    expect(staggers, isEmpty);
    expect(ragdoll.isLimp, isFalse);
    expect(knock.blows, 0);

    // The dodge over (a hop back gone its travel), it fights again.
    for (var i = 0; i < 60 * 3 && fighter.isDodging; i++) {
      step();
    }
    expect(fighter.isDodging, isFalse);
    expect(knock.evading, isFalse);
    expect(animator.parameters['dodging'], isFalse);
    if (move == FightMoves.hopBack) {
      expect(at.z - start.z, closeTo(FightMoves.hopBack.travel, 0.05), reason: 'hopped back from the player');
    } else {
      expect(at.z - start.z, closeTo(0, 1e-6), reason: 'weaved on the spot');
    }
  });
}
