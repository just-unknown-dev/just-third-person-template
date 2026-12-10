// The world builder demo in level_01, in the game: the hut's tiles from
// their library and solid, the lamps from their prefab, and the platform
// riding its route.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_world_builder_kit/just_world_builder_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ThirdPersonGame game;

  setUp(() async {
    game = await ThirdPersonGame.start(run: false);
    addTearDown(game.dispose);
  });

  World world() => game.engine.world;
  Entity named(String name) => world().findEntityByName(name)!;
  Vector3 at(Entity e) => e.getComponent<TransformComponent>()!.position;
  void step({int frames = 60}) {
    for (var i = 0; i < frames; i++) {
      game.engine.world.update(1 / 60);
    }
  }

  /// The files the demo's pieces read, read.
  Future<void> loaded() async {
    await MeshLibraries.of(world().context).load(named('Hut').getComponent<GridTiles3DComponent>()!.library);
    step(frames: 2);
  }

  test('the hut is there and solid', () async {
    await loaded();
    final hut = named('Hut').getComponent<GridTiles3DComponent>()!;
    expect(hut.loaded!.items.map((i) => i.name), contains('Wall'));
    expect(hut.solidParts, isNotEmpty);
  });

  test('the level\'s tiles are read before it runs', () {
    // ThirdPersonGame.start awaited WorldBuilderKit.ready: nothing read
    // here, and no step taken yet.
    expect(named('Hut').getComponent<GridTiles3DComponent>()!.loaded, isNotNull);
  });

  test('the hut\'s floor is solid where it is drawn, not a cell above it', () {
    final hut = named('Hut');
    final boxes = hut.getComponent<GridTiles3DComponent>()!.solidParts.whereType<SolidBox>().toList();
    expect(boxes.where((b) => (b.halfY - 0.1).abs() < 1e-6), isNotEmpty, reason: 'the floors, 0.2 m slabs');
    expect(boxes.every((b) => b.halfX <= 1 + 1e-6), isTrue, reason: 'no row merged into one solid block');
    // A ball dropped onto the floor tile in cell (1, -1, 0): its slab's
    // top is 0.2 m up.
    final at = hut.getComponent<TransformComponent>()!.position;
    final ball = world().createEntityWithComponents([
      TransformComponent(position: Vector3(at.x + 3, -3, at.z + 1)),
      Sphere3DComponent(radius: 0.3),
      RigidBody3DComponent(),
      Collider3DComponent(shape: Collider3DShape.matchShape),
    ], name: 'Test ball');
    step(frames: 150);
    expect(at.y, 0);
    expect(ball.getComponent<TransformComponent>()!.position.y, closeTo(-0.5, 0.2), reason: 'on the slab (+Y is down)');
  });

  test('the lamps come from their prefab, placed where the scene says', () {
    final lamp = named('Lamp 1');
    expect([at(lamp).x, at(lamp).z], [-6, -11.8]);
    final pole = world().entities.firstWhere(
      (e) => e.name == 'Pole' && e.getComponent<ParentComponent>()?.parentId == lamp.id,
    );
    expect(at(pole).y, closeTo(-1.5, 1e-6));
    expect(pole.getComponent<Primitive3DComponent>(), isA<Cylinder3DComponent>());
  });

  test('the platform rides its route and back', () {
    final platform = named('Route platform');
    step(frames: 2);
    final start = Vector3.copy(at(platform));
    step(frames: 120);
    expect((at(platform) - start).length, greaterThan(1), reason: 'on its way');
    expect(at(platform).y, lessThan(start.y), reason: 'up the route (+Y is down)');
  });
}
