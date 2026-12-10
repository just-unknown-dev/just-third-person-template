// The game in a real window, drawing with Flutter GPU and running on Jolt:
//   flutter test integration_test -d windows
// The player walks forward on the touch stick for three seconds; what was
// drawn is saved to build/walk.png (desktop). Then the camera turns round
// to the shape garden behind the start: build/shapes.png. Also runs on a
// phone:
//   flutter test integration_test -d <device id>
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_third_person_template/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the player walks across the level, drawn in 3D', (tester) async {
    final game = (await tester.runAsync(() => ThirdPersonGame.start()))!;
    final service = game.engine.graphics3D!;
    expect(service.isSupported, isTrue, reason: service.unsupportedReason);
    await tester.runAsync(() async {
      for (final e in game.engine.world.query([ModelComponent])) {
        await service.models.load(e.getComponent<ModelComponent>()!.model);
      }
    });

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: ThirdPersonApp(game: game)));
    final playerEntity = game.engine.world.findEntityByName('Player')!;
    playerEntity.getComponent<InputComponent>()!.playerIndex = -1;
    final start = playerEntity.getComponent<TransformComponent>()!.position.z;
    game.engine.input.onScreen.setStick('moveStick', const Offset(0, -1));
    final watch = Stopwatch()..start();
    var frames = 0;
    while (watch.elapsedMilliseconds < 3000) {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    }
    game.engine.input.onScreen.setStick('moveStick', Offset.zero);
    await tester.runAsync(() async => service.sceneRenderer.lastFrame);
    await tester.pump(const Duration(milliseconds: 16));

    final walked = playerEntity.getComponent<TransformComponent>()!.position.z - start;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    final png = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      File('build/walk.png').writeAsBytesSync(png.buffer.asUint8List());
    }
    final px = (await tester.runAsync(() => readPixels(image)))!;
    final sky = px.atFraction(0.5, 0.04);
    // ignore: avoid_print
    print('WALK ${image.width}x${image.height} walked ${walked.toStringAsFixed(2)} m in $frames frames, '
        'sky $sky, coins ${game.coins.value}, ${service.renderer.stats}');
    expect(walked, greaterThan(2), reason: 'it walked');
    expect(sky[2], greaterThan(sky[0]), reason: 'a blue sky at the top: $sky');
    expect(service.renderer.stats.instances, greaterThan(3), reason: 'the player and the level around it');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(game.dispose);
  });

  testWidgets('the shape garden behind the start is drawn', (tester) async {
    final game = (await tester.runAsync(() => ThirdPersonGame.start()))!;
    final service = game.engine.graphics3D!;
    expect(service.isSupported, isTrue, reason: service.unsupportedReason);
    await tester.runAsync(() async {
      for (final e in game.engine.world.query([ModelComponent])) {
        await service.models.load(e.getComponent<ModelComponent>()!.model);
      }
    });
    // Looking back from the start, at the garden.
    game.engine.world.findEntityByName('Camera')!.getComponent<OrbitFollowComponent>()!
      ..yaw = math.pi
      ..pitch = -0.45
      ..distance = 9;

    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: ThirdPersonApp(game: game)));
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.runAsync(() async => service.sceneRenderer.lastFrame);
    await tester.pump(const Duration(milliseconds: 16));

    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(() => boundary.toImage()))!;
    final png = (await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png)))!;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      File('build/shapes.png').writeAsBytesSync(png.buffer.asUint8List());
    }
    final shapes = service.sceneRenderer.debugShapeInstances.whereType<MeshInstance>().toList();
    // ignore: avoid_print
    print('SHAPES ${shapes.length} drawn, ${service.renderer.stats}');
    // Every shape in level_01 is drawn, not only the garden's: 22 in all.
    // The garden behind the start has 8 (Ramp, Stairs, Arch, Pillar,
    // Hexagon, Push Cube, Ball, Orb), the Blockout 5 cubes, the route 5
    // (Route platform, Stairs_0, Block_0, Floor_0, Floor_1), and the two
    // lamp posts (assets/prefabs/lamp_post.prefab.json) a pole and a bulb
    // each. Count them again when a shape is added to or taken from the level.
    expect(shapes, hasLength(22), reason: 'every shape in level_01 has its mesh');
    expect(shapes.where((s) => s.visible), hasLength(22));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(game.dispose);
  });
}
