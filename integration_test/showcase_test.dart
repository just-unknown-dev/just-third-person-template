// Showcase screenshots of the 3-D engine, for pub.dev and the README:
//   flutter test integration_test/showcase_test.dart -d windows
// Each shot loads a level, frames it with a shot camera, lets it run
// (bodies settle, coins spin), and saves the game view as a 1920 × 1080 PNG
// in build/showcase/.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_template/game/third_person_game.dart';

/// One screenshot: [level] run for [seconds] with the camera set by
/// [setUp], then saved as [file].
class Shot {
  const Shot(this.file, this.level, {this.seconds = 2, this.setUp});

  final String file;
  final String level;
  final double seconds;

  /// Last touches before the run: where the camera looks from.
  final void Function(Engine engine)? setUp;
}

void orbit(Engine engine, {required double yaw, required double pitch, required double distance}) {
  engine.world.findEntityByName('Camera')!.getComponent<OrbitFollowComponent>()!
    ..yaw = yaw
    ..pitch = pitch
    ..distance = distance
    ..maxDistance = math.max(distance, 12);
}

/// Switches on the level's shot camera [name]; it outranks the player's.
/// The temple (`showcase_3d_old`) has 'Shot player', 'Shot temple' and
/// 'Shot garden'.
void Function(Engine) camera(String name) => (engine) =>
    engine.world.findEntityByName(name)!.getComponent<VirtualCameraComponent>()!.enabled = true;

/// Adds a shot camera at [eye] that looks at [target]; it outranks the
/// player's. The world is y-down: y = -2 is two metres up.
void Function(Engine) shotFrom(Vector3 eye, Vector3 target, {double fieldOfView = 0.9}) => (engine) {
  engine.world
    ..createEntityWithComponents([TransformComponent(position: target)], name: 'Shot focus')
    ..createEntityWithComponents([
      TransformComponent(position: eye),
      VirtualCameraComponent(
        priority: 50,
        follow: const EntityTarget.name('Shot focus'),
        projection: CameraProjection.perspective,
        fieldOfView: fieldOfView,
        nearClip: 0.1,
        farClip: 300,
      ),
      LookAtComponent(),
    ], name: 'Shot');
};

/// The training arena: the ring in the middle, the glass tower behind it,
/// the jump course to the west and the gallery of shapes to the east.
const showcase = 'assets/scenes/showcase_3d.scene.json';

final shots = [
  // The player in the ring, the tower and the bridge behind.
  Shot('3d_player', showcase, setUp: shotFrom(Vector3(1.9, -2.0, 4.3), Vector3(-1.0, -0.7, 13))),
  // The whole arena from above its south-west corner.
  Shot('3d_arena', showcase, setUp: shotFrom(Vector3(-15, -12, -4), Vector3(2, -2, 16))),
  // The gallery: a shape on each pedestal, each in its own material.
  Shot('3d_gallery', showcase, setUp: shotFrom(Vector3(2.4, -3.2, 8.3), Vector3(9.0, -2.1, 8.3), fieldOfView: 0.7)),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shot in shots) {
    testWidgets('screenshot ${shot.file}', (tester) async {
      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final game = (await tester.runAsync(() => ThirdPersonGame.start(level: shot.level)))!;
      final engine = game.engine;
      final service = engine.graphics3D!;
      expect(service.isSupported, isTrue, reason: service.unsupportedReason);
      await tester.runAsync(() async {
        for (final e in engine.world.query([ModelComponent])) {
          await service.models.load(e.getComponent<ModelComponent>()!.model);
        }
      });
      shot.setUp?.call(engine);

      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(key: key, child: GameWidget(engine: engine, showFPS: false)),
        ),
      );
      final frames = (shot.seconds * 60).round();
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.runAsync(() async => service.sceneRenderer.lastFrame);
      await tester.pump(const Duration(milliseconds: 16));

      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        return data!.buffer.asUint8List();
      });
      final out = File('build/showcase/${shot.file}.png')..createSync(recursive: true);
      out.writeAsBytesSync(bytes!);
      // ignore: avoid_print
      print('SHOT ${out.path} ${bytes.length} bytes, ${service.renderer.stats}');

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(game.dispose);
    });
  }
}
