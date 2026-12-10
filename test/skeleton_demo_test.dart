// The skeleton features: the player's humanoid bones found by name; the
// dummy (the CC0 mannequin) able to play the player's idle retargeted onto
// it; the player's wave through its right arm alone; the level's enemies
// able to go limp, and the player's feet placed; a player near a standing
// dummy waving.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_template/game/game_components.dart';

const _player = 'assets/models/player.glb';
const _dummy = 'assets/models/mannequin.glb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ModelData> model(String path) => loadModelData(File(path).readAsBytesSync(), name: path);

  RigFile autoRig(ModelData m) {
    final t = SkeletonTopology.of(m);
    return HumanoidAutoMap.map([for (var n = 0; n < t.nodeCount; n++) t.nameOf(n)], t.parents).toRig();
  }

  test("the player's and the dummy's humanoid bones are found by name", () async {
    expect(autoRig(await model(_player)).missingRequired, isEmpty);
    expect(autoRig(await model(_dummy)).missingRequired, isEmpty);
  });

  test("the dummy plays the player's idle, retargeted", () async {
    final sources = ClipSources3D(
      (path) async => File(path).readAsBytesSync(),
      Skeletons3D((path) async => File(path).existsSync() ? File(path).readAsBytesSync() : null),
    );
    final playerSource = (await sources.sourceData(_player))!;
    final dummy = (await sources.sourceData(_dummy))!;
    final idle = playerSource.animations.singleWhere((a) => a.name == 'idle');
    final baked = await sources.bake(
      source: playerSource,
      sourcePath: _player,
      target: dummy,
      targetPath: _dummy,
      clip: idle,
      name: '$_player#idle',
    );
    expect(baked, isNotNull);
    expect(baked!.channels, isNotEmpty);
    final graph = AnimatorGraph.parse(File('assets/animators/dummy.animator.json').readAsStringSync());
    expect(graph.validate(), isEmpty);
    expect(graph.playedClips, {'$_player#idle'});
  });

  test('the player waves through its right arm alone', () {
    final graph = AnimatorGraph.parse(File('assets/animators/player.animator.json').readAsStringSync());
    expect(graph.validate(), isEmpty);
    final wave = graph.layers.singleWhere((l) => l.name == 'Wave');
    expect(wave.weightParam, 'greet');
    expect(wave.mask.meshSpace, isTrue);
    final mask = BoneMaskFile.parse(File(wave.mask.asset).readAsStringSync());
    expect(mask.entries.map((e) => e.group), ['rightArm', 'rightHand']);
    expect(mask.validate(), isEmpty);
  });

  test("the level's enemies can go limp; the player places its feet", () {
    final scene = jsonDecode(File('assets/scenes/level_01.scene.json').readAsStringSync()) as Map<String, dynamic>;
    final entities = (scene['entities'] as List).cast<Map<String, dynamic>>();
    List<String> types(List components) => [for (final c in components.cast<Map<String, dynamic>>()) c['type'] as String];
    // Every enemy in the level an instance of the enemy prefab, which a blow
    // knocks down as a ragdoll.
    final enemies = entities.where((e) => (e['name'] as String).startsWith('Enemy')).toList();
    expect(enemies, isNotEmpty);
    expect(enemies.map((e) => (e['prefab'] as Map)['path']), everyElement('assets/prefabs/enemy.prefab.json'));
    final prefab = jsonDecode(File('assets/prefabs/enemy.prefab.json').readAsStringSync()) as Map<String, dynamic>;
    final top = (prefab['entities'] as List).cast<Map<String, dynamic>>().single;
    expect(types(top['components'] as List), containsAll(['Ragdoll3DComponent', 'KnockDown3DComponent', 'ModelComponent']));
    final player = entities.singleWhere((e) => e['name'] == 'Player');
    expect(types(player['components'] as List), contains('FootPlacement3DComponent'));
  });

  test('a player near a standing dummy waves', () {
    final world = World()..initialize();
    addTearDown(world.dispose);
    world.addSystem(KnockDown3DSystem());
    final animator = AnimatorComponent();
    final player = world.createEntityWithComponents([TransformComponent(), animator], name: 'Player');
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(2, 0, 0)),
      Ragdoll3DComponent(),
      KnockDown3DComponent(greetDistance: 3),
    ], name: 'Dummy');
    world.update(1 / 60);
    expect(animator.parameters['greet'], 1.0);
    player.getComponent<TransformComponent>()!.position.setValues(10, 0, 0);
    world.update(1 / 60);
    expect(animator.parameters['greet'], 0.0);
  });
}
