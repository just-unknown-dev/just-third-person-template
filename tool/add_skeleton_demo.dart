// Adds the skeleton demo to the level as it is (shaped in the editor since
// make_level.dart wrote it, so not written again): a CC0 mannequin, "Dummy",
// playing the player's idle retargeted onto it, which a punch knocks down as
// a ragdoll and which gets up again; the player's feet placed on the ground
// and its head turned to the dummy. Also writes the dummy's animator graph
// and the right-arm mask the player waves through. Run once after
// tool/make_models.dart (it skips what is there already):
//
//   flutter test tool/add_skeleton_demo.dart
//
// Engine axes: metres, +Y down.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/game_components.dart';
import 'package:just_world_builder_kit/just_world_builder_kit.dart';

const _scene = 'assets/scenes/level_01.scene.json';

void main() {
  test('adds the skeleton demo to the level', () {
    final context = EngineContext()
      ..install(Graphics3D())
      ..install(Physics3D())
      ..install(ThirdPersonKit.extension)
      ..install(WorldBuilderKit.extension)
      ..install(GameComponents.extension);
    Map<String, dynamic> encode(Component c) => context.definitions.encode(c)!;

    final scene = jsonDecode(File(_scene).readAsStringSync()) as Map<String, dynamic>;
    final entities = (scene['entities'] as List).cast<Map<String, dynamic>>();
    if (!entities.any((e) => e['name'] == 'Dummy')) {
      entities.add({
        'name': 'Dummy',
        'parentName': null,
        'components': [
          // Unturned, it faces the player at the start (the model's front).
          encode(TransformComponent(position: Vector3(1.5, 0, 3))),
          encode(ModelComponent(model: 'assets/models/mannequin.glb')),
          encode(AnimationPlayerComponent(clip: 'idle')),
          encode(AnimatorComponent(graphPath: 'assets/animators/dummy.animator.json')),
          encode(Ragdoll3DComponent(mass: 60, getUpSeconds: 0.9)),
          encode(KnockDown3DComponent()),
        ],
      });
    }
    final player = entities.firstWhere((e) => e['name'] == 'Player');
    final components = (player['components'] as List).cast<Map<String, dynamic>>();
    bool has(String type) => components.any((c) => c['type'] == type);
    if (!has('FootPlacement3DComponent')) components.add(encode(FootPlacement3DComponent()));
    if (!has('LookAt3DComponent')) {
      // Only near it: the player does not crane round at it across the level.
      components.add(encode(LookAt3DComponent(target: const EntityTarget.name('Dummy'), clampDegrees: 60, maxDistance: 6)));
    }
    const encoder = JsonEncoder.withIndent('  ');
    File(_scene).writeAsStringSync('${encoder.convert(scene)}\n');

    // The dummy plays the player's clips, retargeted onto its own bones.
    File('assets/animators/dummy.animator.json').writeAsStringSync(
      '${const AnimatorGraph(
        entry: 'Idle',
        states: [AnimatorState(name: 'Idle', clip: 'assets/models/player.glb#idle')],
      ).encode()}\n',
    );
    // The player waves with its right arm alone, over whatever else it does.
    Directory('assets/masks').createSync(recursive: true);
    File('assets/masks/right_arm.bonemask.json').writeAsStringSync(
      '${const BoneMaskFile(
        space: BoneMaskSpace.mesh,
        entries: [BoneMaskEntry(group: 'rightArm'), BoneMaskEntry(group: 'rightHand')],
      ).encode()}\n',
    );

    // What was written loads.
    final world = World(context: context)..initialize();
    addTearDown(world.dispose);
    final loaded = SceneLoader.load(world, jsonDecode(File(_scene).readAsStringSync()) as Map<String, dynamic>);
    expect(loaded.where((e) => e.name == 'Dummy'), hasLength(1));
  });
}
