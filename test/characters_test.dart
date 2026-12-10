// The level's NPCs and enemies (tool/add_characters.dart): their prefabs,
// the player's own model in their own colours, and the five of them in
// level_01; an NPC wanders near where it starts and stops to turn and wave
// at the player near it; an enemy waits out of sight, runs at the player in
// sight and throws a chain of the player's own strikes in reach — each blow
// coming home on the player told — and goes back when led too far from
// where it started.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart' show ComboSet;
import 'package:just_third_person_template/game/game_components.dart';

const _model = 'assets/models/player.glb';
const _combos = 'assets/models/player.combos.json';

/// Which way [transform] has the model facing, flat: its front is -Z unturned.
Vector3 _front(TransformComponent transform) {
  final q = Quaternion.identity();
  transform.rotationInto(q);
  final front = Vector3(0, 0, -1);
  q.rotate(front);
  return (front..y = 0)..normalize();
}

double _flat(Vector3 a, Vector3 b) => math.sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z));

void main() {
  test('the prefabs are the player model in their own colours; level_01 has two NPCs and three enemies', () {
    PrefabFile prefab(String name) => PrefabFile.parse(File('assets/prefabs/$name.prefab.json').readAsStringSync());
    final npc = prefab('npc'), enemy = prefab('enemy');
    expect(npc.validate(), isEmpty);
    expect(enemy.validate(), isEmpty);
    Map<String, dynamic> fields(PrefabFile p, String type) =>
        (p.entities.single.components.firstWhere((c) => c['type'] == type)['fields'] as Map).cast<String, dynamic>();
    Set<String> types(PrefabFile p) => {for (final c in p.entities.single.components) c['type'] as String};

    expect(fields(npc, 'ModelComponent')['model'], _model);
    expect(fields(enemy, 'ModelComponent')['model'], _model);
    expect(fields(npc, 'ModelComponent')['materials'], {'JGE_Coral': 'assets/materials/npc_teal.material.json'});
    expect(fields(enemy, 'ModelComponent')['materials'], {
      'JGE_Coral': 'assets/materials/enemy_charcoal.material.json',
      'JGE_Light': 'assets/materials/enemy_coral.material.json',
    });
    // Each colour its own, none the player's coral body.
    final colours = {
      for (final m in ['npc_teal', 'enemy_charcoal', 'enemy_coral'])
        m: (jsonDecode(File('assets/materials/$m.material.json').readAsStringSync()) as Map)['color'],
    };
    expect(colours.values.toSet(), hasLength(3));
    expect(colours['npc_teal'], isNot(colours['enemy_charcoal']));

    expect(types(npc), containsAll(['Npc3DComponent', 'AnimatorComponent', 'LookAt3DComponent']));
    expect(types(enemy), containsAll(['Enemy3DComponent', 'AnimatorComponent', 'Ragdoll3DComponent', 'KnockDown3DComponent']));
    // The player does not wave at an enemy; its blows stagger one, and the
    // third in quick succession knocks it down.
    expect(fields(enemy, 'KnockDown3DComponent')['greetDistance'], 0);
    expect(fields(enemy, 'KnockDown3DComponent')['blowsToFall'], 3);

    // Their graphs, playing the player model's clips: the enemy every strike
    // of the player's combo set.
    final combos = ComboSet.parse(File(_combos).readAsStringSync());
    final npcGraph = AnimatorGraph.parse(File(fields(npc, 'AnimatorComponent')['graphPath'] as String).readAsStringSync());
    final enemyGraph = AnimatorGraph.parse(File(fields(enemy, 'AnimatorComponent')['graphPath'] as String).readAsStringSync());
    expect(npcGraph.validate(), isEmpty);
    expect(enemyGraph.validate(), isEmpty);
    expect(npcGraph.atlasPath, _model);
    expect(enemyGraph.atlasPath, _model);
    expect({for (final s in enemyGraph.states) s.name}, containsAll(combos.strikes.keys));
    // Its dodges and its flinch, on the triggers of their clips.
    final clipOf = {for (final s in enemyGraph.states) s.name: s.clipName};
    expect(clipOf, containsPair('Dodge', 'dodge'));
    expect(clipOf, containsPair('DodgeBack', 'dodge_back'));
    expect(clipOf, containsPair('Hit', 'hit'));
    for (final trigger in ['dodge', 'dodge_back', 'hit']) {
      expect(
        enemyGraph.transitions.where((t) => t.from == AnimatorTransition.anyState && t.conditions.single.parameter == trigger),
        hasLength(1),
        reason: '$trigger from anywhere',
      );
    }
    expect(npcGraph.layers.single.machine.states.single.clipName, 'hand_raise');

    final scene = jsonDecode(File('assets/scenes/level_01.scene.json').readAsStringSync()) as Map<String, dynamic>;
    final instances = [
      for (final e in (scene['entities'] as List).cast<Map<String, dynamic>>())
        if (e['prefab'] case {'path': final String path}) (e['name'] as String, path),
    ];
    expect(instances.where((i) => i.$2 == 'assets/prefabs/npc.prefab.json').map((i) => i.$1), ['NPC 1', 'NPC 2']);
    expect(instances.where((i) => i.$2 == 'assets/prefabs/enemy.prefab.json').map((i) => i.$1), ['Enemy 1', 'Enemy 2', 'Enemy 3']);
  });

  group('an NPC', () {
    late World world;
    late Entity player, npc;
    late Npc3DComponent wander;
    late AnimatorComponent animator;

    void step([int frames = 1]) {
      for (var i = 0; i < frames; i++) {
        world.update(1 / 60);
      }
    }

    setUp(() {
      world = World(context: EngineContext())..initialize();
      world.addSystem(Npc3DSystem());
      player = world.createEntityWithComponents([TransformComponent(position: Vector3(30, 0, 30))], name: 'Player');
      wander = Npc3DComponent(wanderRadius: 3, pause: 0.5);
      animator = AnimatorComponent();
      npc = world.createEntityWithComponents([TransformComponent(), wander, animator], name: 'NPC');
    });
    tearDown(() => world.dispose());

    test('wanders within its radius at its pace, standing a while at each point', () {
      final home = Vector3.zero(), position = npc.getComponent<TransformComponent>()!.position;
      var furthest = 0.0, walked = 0, stood = 0, walking = 0;
      for (var i = 0; i < 60 * 30; i++) {
        step();
        furthest = math.max(furthest, _flat(position, home));
        final speed = animator.parameters['planarSpeed'] as double;
        expect(speed, anyOf(0.0, wander.walkSpeed));
        if (speed > 0) {
          walked++;
          walking++;
          // Facing where it walks, once it has turned to it.
          final to = (wander.target! - position)..y = 0;
          if (walking > 60 && to.length > 0.2) {
            expect(_front(npc.getComponent<TransformComponent>()!).dot(to.normalized()), greaterThan(0.9));
          }
        } else {
          stood++;
          walking = 0;
        }
        expect(position.y, 0, reason: 'on the ground');
      }
      expect(furthest, lessThanOrEqualTo(wander.wanderRadius + 1e-6));
      expect(furthest, greaterThan(0.5), reason: 'it went somewhere');
      expect(walked, greaterThan(60), reason: 'it walked');
      expect(stood, greaterThan(60), reason: 'and stood');
      expect(animator.parameters['greet'], 0.0, reason: 'nobody to wave at');
    });

    test('with the player near, it stops, turns to it and waves', () {
      step(30);
      player.getComponent<TransformComponent>()!.position.setValues(2, 0, 1);
      step(120);
      final at = Vector3.copy(npc.getComponent<TransformComponent>()!.position);
      step(60);
      expect(npc.getComponent<TransformComponent>()!.position, at, reason: 'standing');
      expect(animator.parameters['planarSpeed'], 0.0);
      expect(animator.parameters['greet'], 1.0);
      final to = (player.getComponent<TransformComponent>()!.position - at)..y = 0;
      expect(_front(npc.getComponent<TransformComponent>()!).dot(to.normalized()), greaterThan(0.99), reason: 'facing the player');

      // The player gone: on it goes.
      player.getComponent<TransformComponent>()!.position.setValues(30, 0, 30);
      step(60 * 6);
      expect(animator.parameters['greet'], 0.0);
    });
  });

  group('an enemy', () {
    late World world;
    late Enemy3DSystem system;
    late Entity player, enemy;
    late Enemy3DComponent fighter;
    late AnimatorComponent animator;
    late ComboSet combos;

    void step([int frames = 1]) {
      for (var i = 0; i < frames; i++) {
        world.update(1 / 60);
      }
    }

    Vector3 at(Entity e) => e.getComponent<TransformComponent>()!.position;

    setUp(() async {
      world = World(context: EngineContext())..initialize();
      system = Enemy3DSystem(loader: (path) => File(path).readAsString());
      world.addSystem(system);
      player = world.createEntityWithComponents([TransformComponent(position: Vector3(0, 0, 30))], name: 'Player');
      fighter = Enemy3DComponent(combosPath: _combos);
      animator = AnimatorComponent();
      enemy = world.createEntityWithComponents([TransformComponent(), fighter, animator], name: 'Enemy');
      combos = ComboSet.parse(File(_combos).readAsStringSync());
      // Its combo set loads.
      for (var i = 0; i < 200 && system.combosAt(_combos) == null; i++) {
        step();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(system.combosAt(_combos), isNotNull);
    });
    tearDown(() => world.dispose());

    test('out of sight, it waits in its guard where it stands', () {
      step(120);
      expect(at(enemy), Vector3.zero());
      expect(animator.parameters['planarSpeed'], 0.0);
      expect(animator.parameters['striking'], isFalse);
      expect(fighter.isChasing, isFalse);
    });

    test("in sight it runs at the player, and in reach throws a chain of the player's strikes", () {
      player.getComponent<TransformComponent>()!.position.setValues(0, 0, 6);
      step();
      expect(fighter.isChasing, isTrue);
      expect(animator.parameters['planarSpeed'], fighter.runSpeed);
      // Turned round to it (from facing away) as it runs.
      step(30);
      expect(fighter.isChasing, isTrue);
      final to = (at(player) - at(enemy))..y = 0;
      expect(_front(enemy.getComponent<TransformComponent>()!).dot(to.normalized()), greaterThan(0.95), reason: 'facing it');
      for (var i = 0; i < 60 * 3 && fighter.strike == null; i++) {
        step();
      }
      expect(fighter.strike, isNotNull, reason: 'it struck');
      expect(_flat(at(enemy), at(player)), lessThanOrEqualTo(fighter.reach + 1e-6));
      expect(animator.parameters['striking'], isTrue);
      expect(animator.parameters['planarSpeed'], 0.0, reason: 'striking where it stands');

      // A chain: each strike the next of the one before, from a chain's
      // first, each on the trigger of its name; each blow comes home on the
      // player standing in reach.
      final blows = <String>[];
      world.events.on<EnemyBlow3DEvent>((e) {
        expect(e.enemy, enemy);
        expect(e.target, player);
        blows.add(e.strike.name);
      });
      final thrown = <String>[];
      for (var i = 0; i < 60 * 12 && (fighter.strike != null || thrown.isEmpty); i++) {
        final name = fighter.strike?.name;
        if (name != null && (thrown.isEmpty || thrown.last != name)) {
          thrown.add(name);
          expect(animator.parameters[name], isTrue, reason: '$name triggered');
        }
        step();
      }
      expect(thrown.length, inInclusiveRange(2, 5));
      final chain = combos.chains.values.firstWhere((c) => c.first == thrown.first);
      expect(thrown, chain.take(thrown.length));
      expect(blows, thrown, reason: 'every blow came home');
      expect(animator.parameters['striking'], isFalse, reason: 'its guard after');
    });

    test('led too far from where it started, it goes back and waits there', () {
      player.getComponent<TransformComponent>()!.position.setValues(0, 0, 6);
      step(30);
      expect(_flat(at(enemy), Vector3.zero()), greaterThan(1));
      player.getComponent<TransformComponent>()!.position.setValues(0, 0, 40);
      step(60 * 10);
      expect(_flat(at(enemy), Vector3.zero()), lessThanOrEqualTo(0.2));
      expect(animator.parameters['planarSpeed'], 0.0);
      expect(fighter.isChasing, isFalse);
    });
  });
}
