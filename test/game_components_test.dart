// The game's own components: the day and night turns over the sky — the sun
// high and bright at noon, a dim bluish moon at midnight, the sky darker,
// the lamps dimmed by day and full at night, the time moving on and round —
// and only while the world plays; things with a Spin3DComponent turn on the spot. The
// showcase arena loads with its day and night on its sky.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_template/game/game_components.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, rendererNullShaders;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  setUp(() async {
    engine = Engine(
      config: EngineConfig(services: [Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders))], extensions: [GameComponents.extension]),
    );
    await engine.initialize();
  });
  tearDown(() => engine.dispose());

  // Which way the sun shines: its forward (+Z) axis in the world. The
  // scene's Y is down, so down is +Y.
  ({double x, double y, double z}) shining(Entity sun) {
    final m = Matrix4.identity();
    sun.getComponent<TransformComponent>()!.localToWorldInto(m);
    return (x: m.storage[8], y: m.storage[9], z: m.storage[10]);
  }

  double brightness(Color c) => (c.r + c.g + c.b) / 3;

  test('noon and midnight: the sun high and bright, then a dim moon; the sky and the lamps follow', () {
    final cycle = DayNightCycle3DComponent(timeOfDay: 0.5, running: false, lampsByDay: 0.35);
    final environment = EnvironmentComponent();
    engine.world.createEntityWithComponents([environment, cycle], name: 'Sky');
    final sunLight = Light3DComponent(kind: Light3DKind.directional, intensity: 1);
    final sun = engine.world.createEntityWithComponents([TransformComponent(), sunLight], name: 'Sun');
    final lamp = Light3DComponent(intensity: 10, range: 8);
    engine.world.createEntityWithComponents([TransformComponent(), lamp], name: 'Lamp');
    engine.world.addSystem(DayNightCycle3DSystem());

    engine.world.update(1 / 60);
    final noonSky = environment.zenith;
    expect(sunLight.intensity, greaterThan(1.2), reason: 'the noon sun');
    expect(shining(sun).y, greaterThan(0.85), reason: 'from high up, down onto the level');
    expect(lamp.intensity, closeTo(3.5, 1e-9), reason: 'lamps dimmed by day');

    cycle.timeOfDay = 0.0;
    engine.world.update(1 / 60);
    expect(sunLight.intensity, inExclusiveRange(0.05, 0.5), reason: 'the moon, dim');
    expect(sunLight.color.b, greaterThan(sunLight.color.r), reason: 'bluish');
    expect(shining(sun).y, greaterThan(0.5), reason: 'the moon shines down too');
    expect(brightness(environment.zenith), lessThan(brightness(noonSky) * 0.3), reason: 'a night sky');
    expect(lamp.intensity, closeTo(10, 1e-9), reason: 'lamps full at night');

    // Sunrise: the sun low in the east, the light warm and weak.
    cycle.timeOfDay = 0.28;
    engine.world.update(1 / 60);
    expect(sunLight.intensity, inExclusiveRange(0.0, 0.8));
    expect(sunLight.color.r, greaterThan(sunLight.color.b), reason: 'a warm, low sun');
  });

  test('the time moves on at its day length and comes round; stopped, or not playing, it stays', () {
    final cycle = DayNightCycle3DComponent(dayLength: 10, timeOfDay: 0.9);
    engine.world.createEntityWithComponents([EnvironmentComponent(), cycle], name: 'Sky');
    engine.world.addSystem(DayNightCycle3DSystem());
    engine.world.update(2);
    expect(cycle.timeOfDay, closeTo(0.1, 1e-9), reason: 'two seconds of a ten-second day, past midnight');
    cycle.running = false;
    engine.world.update(2);
    expect(cycle.timeOfDay, closeTo(0.1, 1e-9));
    cycle.running = true;
    engine.world.update(0);
    expect(cycle.timeOfDay, closeTo(0.1, 1e-9), reason: 'a world not playing (the editor) changes nothing');
  });

  test('a Spin3DComponent turns its entity about the vertical, from the turn it was placed with', () {
    final transform = TransformComponent(euler: Vector3(0, 0.5, 0));
    engine.world.createEntityWithComponents([transform, Spin3DComponent(speed: 1)], name: 'Exhibit');
    engine.world.addSystem(Spin3DSystem());
    engine.world.update(0.25);
    final e = Vector3.zero();
    transform.eulerInto(e);
    expect(e.y, closeTo(0.75, 1e-6));
    expect(e.x, closeTo(0, 1e-9));
    expect(e.z, closeTo(0, 1e-9));
  });

  test('the showcase arena has its day and night on its sky, and the game knows both components', () {
    final scene = jsonDecode(File('assets/scenes/showcase_3d.scene.json').readAsStringSync()) as Map<String, dynamic>;
    final sky = (scene['entities'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['name'] == 'Sky');
    final types = [for (final c in (sky['components'] as List).cast<Map>()) c['type']];
    expect(types, containsAll(['EnvironmentComponent', 'DayNightCycle3DComponent']));
    expect(ThirdPersonGame.extensions, contains(GameComponents.extension));
    expect(engine.context.definitions.definitionByType('DayNightCycle3DComponent'), isNotNull);
    expect(engine.context.definitions.definitionByType('Spin3DComponent'), isNotNull);
  });
}
