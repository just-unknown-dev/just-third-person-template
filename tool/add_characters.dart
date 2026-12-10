// Adds the level's NPCs and enemies: the player's own model (jge_default) in
// their own colours, as prefabs placed in level_01 (shaped in the editor
// since make_level.dart wrote it, so only added to). Writes:
//
//   assets/materials/npc_teal.material.json, enemy_charcoal.material.json,
//     enemy_coral.material.json        — their colours, over the model's own
//   assets/animators/npc.animator.json — idle and walk by speed; a wave on
//                                        the right arm (greet)
//   assets/animators/enemy.animator.json — its guard's bounce, walk and run
//                                        by speed; a state per strike of
//                                        the player's combo set; its dodges
//                                        and its flinch
//   assets/prefabs/npc.prefab.json, enemy.prefab.json
//
// and adds two NPCs and three enemies to the level (it skips those there
// already). Run it after changing it:
//
//   flutter test tool/add_characters.dart
//
// Engine axes: metres, +Y down; the ground's top is at y = 0.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/game_components.dart';
import 'package:just_world_builder_kit/just_world_builder_kit.dart';

const _scene = 'assets/scenes/level_01.scene.json';
const _model = 'assets/models/player.glb';
const _combos = 'assets/models/player.combos.json';

const _npcPrefab = 'assets/prefabs/npc.prefab.json';
const _enemyPrefab = 'assets/prefabs/enemy.prefab.json';

// Their colours: the NPCs teal; the enemies charcoal with coral joints, the
// player's colours turned round. The model's own materials are JGE_Coral
// (its body) and JGE_Light (its joints).
const _teal = 0xFF2BB3A7, _charcoal = 0xFF34373E, _coral = 0xFFF5746F;

// How fast the player's walk and run plant their feet, played as authored
// (m/s; tool/make_level.dart): what their speeds are timed by.
const _walkFeet = 1.82, _runFeet = 5.96;

/// [clip] at [speed] m/s along the ground, played so its feet keep up.
AnimatorBlendMotion _stride(String clip, double speed, double feet) =>
    AnimatorBlendMotion(clip: clip, threshold: speed, speed: double.parse((speed / feet).toStringAsFixed(3)));

/// An NPC: standing to strolling by `planarSpeed` (Npc3DSystem sets it), and
/// a wave through its right arm alone while `greet` is 1.
AnimatorGraph _npcGraph(Npc3DComponent npc) => AnimatorGraph(
  atlasPath: _model,
  parameters: const [
    AnimatorParameter(name: 'planarSpeed'),
    AnimatorParameter(name: 'greet'),
  ],
  entry: 'Move',
  layers: const [
    AnimatorLayer(
      name: 'Wave',
      weightParam: 'greet',
      mask: AnimatorMask(asset: 'assets/masks/right_arm.bonemask.json', meshSpace: true),
      machine: AnimatorMachine(
        entry: 'Wave',
        states: [AnimatorState(name: 'Wave', clip: 'hand_raise', loop: true)],
      ),
    ),
  ],
  states: [
    AnimatorState(
      name: 'Move',
      blend: AnimatorBlendTree(
        parameter: 'planarSpeed',
        motions: [const AnimatorBlendMotion(clip: 'idle', threshold: 0), _stride('walk', npc.walkSpeed, _walkFeet)],
      ),
    ),
  ],
);

/// An enemy's dodges and flinch: trigger and clip → its state, and the bool
/// that is true while it lasts.
const Map<String, (String, String)> _defenseMoves = {
  'dodge': ('Dodge', 'dodging'),
  'dodge_back': ('DodgeBack', 'dodging'),
  'hit': ('Hit', 'flinching'),
};

/// An enemy: its guard's bounce standing, walking back and running at the
/// player by `planarSpeed`; each strike of [combos] once on the trigger of
/// its name, back to moving when `striking` goes false; a duck and weave, a
/// hop back and a flinch on `dodge`, `dodge_back` and `hit` (a flinch again
/// for a second blow), back to moving when `dodging` or `flinching` goes
/// false (Enemy3DSystem sets them all).
AnimatorGraph _enemyGraph(ComboSet combos, Enemy3DComponent enemy) => AnimatorGraph(
  atlasPath: _model,
  parameters: [
    const AnimatorParameter(name: 'planarSpeed'),
    const AnimatorParameter(name: 'striking', type: AnimatorParameterType.bool),
    for (final strike in combos.strikes.keys) AnimatorParameter(name: strike, type: AnimatorParameterType.trigger),
    for (final move in _defenseMoves.keys) AnimatorParameter(name: move, type: AnimatorParameterType.trigger),
    const AnimatorParameter(name: 'dodging', type: AnimatorParameterType.bool),
    const AnimatorParameter(name: 'flinching', type: AnimatorParameterType.bool),
  ],
  entry: 'Move',
  states: [
    AnimatorState(
      name: 'Move',
      blend: AnimatorBlendTree(
        parameter: 'planarSpeed',
        motions: [
          const AnimatorBlendMotion(clip: 'combat_bounce', threshold: 0),
          _stride('walk', enemy.walkSpeed, _walkFeet),
          _stride('run', enemy.runSpeed, _runFeet),
        ],
      ),
    ),
    for (final (row, chain) in combos.chains.values.indexed)
      for (final (column, strike) in chain.indexed)
        AnimatorState(name: strike, loop: false, x: 260 + 220.0 * column, y: 160.0 * row),
    for (final (row, MapEntry(key: clip, value: (state, _))) in _defenseMoves.entries.indexed)
      AnimatorState(name: state, clip: clip, loop: false, x: 0, y: 200.0 + 160 * row),
  ],
  transitions: [
    for (final strike in combos.strikes.keys)
      AnimatorTransition(
        from: AnimatorTransition.anyState,
        to: strike,
        conditions: [AnimatorCondition(parameter: strike)],
        duration: 0.08,
      ),
    for (final strike in combos.strikes.keys)
      AnimatorTransition(
        from: strike,
        to: 'Move',
        conditions: const [AnimatorCondition(parameter: 'striking', value: false)],
        duration: 0.12,
      ),
    // A dodge or a flinch from wherever it is, before a strike's end.
    for (final MapEntry(key: clip, value: (state, _)) in _defenseMoves.entries)
      AnimatorTransition(
        from: AnimatorTransition.anyState,
        to: state,
        conditions: [AnimatorCondition(parameter: clip)],
        priority: 1,
        duration: clip == 'hit' ? 0.06 : 0.08,
        canTransitionToSelf: clip == 'hit',
      ),
    for (final (state, held) in _defenseMoves.values)
      AnimatorTransition(
        from: state,
        to: 'Move',
        conditions: [AnimatorCondition(parameter: held, value: false)],
        duration: 0.25,
      ),
  ],
);

/// A rotation (as a scene saves it, radians) turning the model at [at] to
/// face [toward]: its front is -Z unturned.
Map<String, double> _facing(Vector3 at, Vector3 toward) {
  final yaw = math.atan2(toward.x - at.x, toward.z - at.z) + math.pi;
  return {'x': 0.0, 'y': (yaw + math.pi) % (2 * math.pi) - math.pi, 'z': 0.0};
}

void main() {
  test('writes the NPC and enemy prefabs and puts them in level_01', () {
    final context = EngineContext()
      ..install(Graphics3D())
      ..install(Physics3D())
      ..install(ThirdPersonKit.extension)
      ..install(WorldBuilderKit.extension)
      ..install(GameComponents.extension);
    Map<String, dynamic> encode(Component c) => context.definitions.encode(c)!;
    const encoder = JsonEncoder.withIndent('  ');

    // Colours.
    void material(String name, int color, double roughness) => File('assets/materials/$name.material.json')
        .writeAsStringSync('${encoder.convert({'formatVersion': 1, 'color': color, 'metallic': 0.0, 'roughness': roughness})}\n');
    material('npc_teal', _teal, 0.45);
    material('enemy_charcoal', _charcoal, 0.5);
    material('enemy_coral', _coral, 0.55);

    // Animator graphs.
    final npc = Npc3DComponent(), enemy = Enemy3DComponent();
    final combos = ComboSet.parse(File(_combos).readAsStringSync());
    File('assets/animators/npc.animator.json').writeAsStringSync(_npcGraph(npc).encode());
    File('assets/animators/enemy.animator.json').writeAsStringSync(_enemyGraph(combos, enemy).encode());

    // Prefabs: one entity each, the player's model in their colours.
    File(_npcPrefab).writeAsStringSync(
      PrefabFile(
        name: 'NPC',
        entities: [
          PrefabEntity(
            id: 'npc',
            name: 'NPC',
            components: [
              encode(TransformComponent()),
              encode(ModelComponent(model: _model, materials: {'JGE_Coral': 'assets/materials/npc_teal.material.json'})),
              encode(AnimationPlayerComponent(clip: 'idle')),
              encode(AnimatorComponent(graphPath: 'assets/animators/npc.animator.json')),
              // Its head turns to the player near it.
              encode(LookAt3DComponent(target: const EntityTarget.name('Player'), clampDegrees: 60, maxDistance: 6)),
              encode(npc),
            ],
          ),
        ],
      ).encode(),
    );
    File(_enemyPrefab).writeAsStringSync(
      PrefabFile(
        name: 'Enemy',
        entities: [
          PrefabEntity(
            id: 'enemy',
            name: 'Enemy',
            components: [
              encode(TransformComponent()),
              encode(
                ModelComponent(
                  model: _model,
                  materials: {
                    'JGE_Coral': 'assets/materials/enemy_charcoal.material.json',
                    'JGE_Light': 'assets/materials/enemy_coral.material.json',
                  },
                ),
              ),
              encode(AnimationPlayerComponent(clip: 'combat_bounce')),
              encode(AnimatorComponent(graphPath: 'assets/animators/enemy.animator.json')),
              // The player's blows stagger it, and the third in quick
              // succession (or a chain's last) knocks it down as a ragdoll;
              // the player does not wave at it.
              encode(Ragdoll3DComponent(mass: 75, getUpSeconds: 0.9)),
              encode(KnockDown3DComponent(greetDistance: 0, blowsToFall: 3)),
              encode(enemy),
            ],
          ),
        ],
      ).encode(),
    );

    // In the level: two NPCs, one on the open ground left of the start, one
    // behind it past the arch; three enemies on the open ground ahead on the
    // left, out of sight of the start but in sight of the coins ahead.
    final start = Vector3.zero();
    final scene = jsonDecode(File(_scene).readAsStringSync()) as Map<String, dynamic>;
    final entities = (scene['entities'] as List).cast<Map<String, dynamic>>();
    void place(String name, String prefab, String id, Vector3 at, {List<PrefabOverride> more = const []}) {
      if (entities.any((e) => e['name'] == name)) return;
      entities.add({
        'name': name,
        'parentName': null,
        'prefab': PrefabInstance(
          path: prefab,
          overrides: [
            PrefabOverride(target: id, component: 'TransformComponent', field: 'position', value: {'x': at.x, 'y': at.y, 'z': at.z}),
            PrefabOverride(target: id, component: 'TransformComponent', field: 'rotation', value: _facing(at, start)),
            ...more,
          ],
        ).toJson(),
      });
    }

    place('NPC 1', _npcPrefab, 'npc', Vector3(-9, 0, -1.5));
    place(
      'NPC 2',
      _npcPrefab,
      'npc',
      Vector3(-1, 0, -12.5),
      more: [const PrefabOverride(target: 'npc', component: 'Npc3DComponent', field: 'wanderRadius', value: 2.5)],
    );
    place('Enemy 1', _enemyPrefab, 'enemy', Vector3(-6, 0, 8.5));
    place('Enemy 2', _enemyPrefab, 'enemy', Vector3(-8.5, 0, 7));
    place('Enemy 3', _enemyPrefab, 'enemy', Vector3(-9, 0, 9.5));
    File(_scene).writeAsStringSync('${encoder.convert(scene)}\n');

    // What was written loads: the graphs, the prefabs, and the level with them.
    expect(AnimatorGraph.parse(File('assets/animators/npc.animator.json').readAsStringSync()).validate(), isEmpty);
    expect(AnimatorGraph.parse(File('assets/animators/enemy.animator.json').readAsStringSync()).validate(), isEmpty);
    expect(PrefabFile.parse(File(_npcPrefab).readAsStringSync()).validate(), isEmpty);
    expect(PrefabFile.parse(File(_enemyPrefab).readAsStringSync()).validate(), isEmpty);
  });
}
