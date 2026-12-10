// The game's sound: what the level plays and where it is heard from, and
// the sounds the play makes (GameAudioSystem) — steps, jumps, landings,
// coins, a respawn, knocks. The player's steps land with its feet, on its own
// model and animator graph.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_physics_engine/testing.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/game/game_audio.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, Pose, rendererNullShaders;

/// What was played, and nothing heard.
typedef _Played = ({String path, double volume, double pitch, Audio3DPosition? at});

class _RecordingAudio extends AudioEngine {
  final List<_Played> played = [];

  @override
  Future<void> preload(List<String> paths) async {}

  @override
  Future<String?> playSfx(
    String path, {
    double volume = 1.0,
    bool loop = false,
    double pan = 0.0,
    double pitch = 1.0,
    double speed = 1.0,
    List<AudioEffect> effects = const [],
    Audio3DPosition? position3D,
    Audio3DSettings settings3D = const Audio3DSettings(),
    AudioChannel channel = AudioChannel.sfx,
  }) async {
    played.add((path: path, volume: volume, pitch: pitch, at: position3D));
    return 'sfx-${played.length}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the level', () {
    late ThirdPersonGame game;
    setUp(() async {
      game = await ThirdPersonGame.start(physics: FakePhysics3DEngine(), run: false);
      addTearDown(game.dispose);
    });

    Entity named(String name) => game.engine.world.findEntityByName(name)!;

    test('is heard from the player, facing like the camera', () {
      final ears = named('Player').getComponent<AudioListenerComponent>()!;
      expect((ears.atCamera, ears.faceCamera), (false, true));
      expect(game.engine.world.query([AudioListenerComponent]), hasLength(1));
    });

    test('the orb hums, the lift drones, the coins sparkle — in 3-D', () {
      final orb = named('Orb').getComponent<AudioSourceComponent>()!;
      expect((orb.clipPath, orb.loop, orb.is3D), ('assets/audio/orb_hum.wav', true, true));
      expect(orb.farCutoff, greaterThan(0), reason: 'muffled from afar');
      final lift = named('Lift').getComponent<AudioSourceComponent>()!;
      expect((lift.is3D, lift.dopplerLevel), (true, 1.0), reason: 'it moves: doppler');
      final pitches = {
        for (var i = 1; i <= 7; i++) named('Coin $i').getComponent<AudioSourceComponent>()!.pitch,
      };
      expect(pitches, hasLength(7), reason: 'no two coins the same loop');
    });

    test('the wind and the music are heard the same everywhere', () {
      final wind = named('Ambience').getComponent<AudioSourceComponent>()!;
      expect((wind.is3D, wind.channel, wind.loop), (false, AudioChannel.ambient, true));
      final music = named('Music').getComponent<AudioStreamComponent>()!;
      expect((music.path, music.loop), ('assets/audio/music.wav', true));
    });

    test('every sound it names is a file the game ships', () {
      final paths = [
        for (final e in game.engine.world.query([AudioSourceComponent]))
          e.getComponent<AudioSourceComponent>()!.clipPath,
        for (final e in game.engine.world.query([AudioStreamComponent]))
          e.getComponent<AudioStreamComponent>()!.path,
        ...GameSounds.all,
      ];
      for (final path in paths) {
        expect(File(path).existsSync(), isTrue, reason: '$path (dart run tool/make_sounds.dart)');
      }
      expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/audio/'));
    });

    test('the play makes its sounds through the game\'s audio system', () {
      expect(game.engine.world.systems.whereType<GameAudioSystem>(), hasLength(1));
    });
  });

  group('GameAudioSystem', () {
    late World world;
    late _RecordingAudio audio;
    late Entity playerEntity;
    late ThirdPersonControllerComponent control;

    setUp(() {
      audio = _RecordingAudio();
      world = World()..initialize();
      addTearDown(world.dispose);
      world.addSystem(GameAudioSystem(audio));
      control = ThirdPersonControllerComponent();
      playerEntity = world.createEntityWithComponents([TransformComponent(position: Vector3(1, 0, 2)), control]);
    });

    void seconds(double s) {
      for (var i = 0; i < (s * 60).round(); i++) {
        world.update(1 / 60);
      }
    }

    Iterable<_Played> steps() => audio.played.where((p) => GameSounds.footsteps.contains(p.path));

    // When each step is heard over the next [s] seconds, from now.
    List<double> stepTimes(double s) {
      final times = <double>[];
      for (var i = 1; i <= (s * 60).round(); i++) {
        final heard = steps().length;
        world.update(1 / 60);
        if (steps().length > heard) times.add(i / 60);
      }
      return times;
    }

    test('walking makes steps at the player, never the same twice running', () {
      control
        ..isGrounded = true
        ..planarVelocity.setValues(2.0, 0, 0);
      seconds(2);
      // 4 m: the first step soon after setting off, then a step of the walk
      // every 0.94 m.
      expect(steps(), hasLength(4));
      final list = steps().toList();
      for (var i = 1; i < list.length; i++) {
        expect(list[i].path, isNot(list[i - 1].path));
      }
      expect([list.first.at!.x, list.first.at!.z], [1, 2]);
    });

    test('with no walk cycle to follow, a step is as long as one of the player\'s clips', () {
      control.isGrounded = true;
      const walk = GameAudioSystem.walkStep, run = GameAudioSystem.runStep;
      for (final (speed, crouching, length) in [
        (1.2, false, walk),
        (2.0, false, walk),
        // Half way, the walk's and the run's cycles mixed half and half.
        (3.25, false, 3.25 * (walk / 2.0 + run / 4.5) / 2),
        (4.5, false, run),
        (5.0, false, run),
        (1.0, true, GameAudioSystem.crouchStep),
      ]) {
        final how = '${crouching ? 'crouched' : 'standing'} at $speed m/s';
        control
          ..planarVelocity.setZero()
          ..isCrouching = crouching;
        seconds(0.1);
        control.planarVelocity.setValues(0, 0, speed);
        final times = stepTimes(3);
        expect(times.first, lessThanOrEqualTo(0.3 * length / speed + 1 / 60), reason: '$how: soon after setting off');
        final each = (times.last - times.first) / (times.length - 1);
        expect(speed * each, closeTo(length, 0.01), reason: how);
      }
    });

    test('standing, or in the air, makes no steps', () {
      control.isGrounded = true;
      seconds(1);
      control
        ..isGrounded = false
        ..planarVelocity.setValues(6, 0, 0);
      seconds(1);
      expect(steps(), isEmpty);
    });

    test('a jump, and a landing as loud as the fall', () async {
      world.events.fire(Jumped3DEvent(playerEntity));
      world.events.fire(Landed3DEvent(playerEntity, 1)); // a step down: quiet
      world.events.fire(Landed3DEvent(playerEntity, 9));
      expect(audio.played.map((p) => p.path), [GameSounds.jump, GameSounds.land]);
      expect(audio.played.last.volume, closeTo(0.75, 1e-9));
    });

    test('a coin where it was taken; a respawn heard as itself', () {
      final coin = world.createEntityWithComponents([TransformComponent(position: Vector3(-3, -1, 7))]);
      world.events.fire(PickupCollected3DEvent(coin, playerEntity, 1));
      world.events.fire(PlayerRespawn3DEvent(playerEntity, Vector3.zero()));
      expect(audio.played.first.path, GameSounds.coin);
      expect([audio.played.first.at!.x, audio.played.first.at!.z], [-3, 7]);
      expect(audio.played.last.path, GameSounds.respawn);
      expect(audio.played.last.at, isNull);
    });

    test('a knock as hard as they met, not a rattle', () {
      final crate = world.createEntityWithComponents([TransformComponent(), RigidBody3DComponent(mass: 15)]);
      final wall = world.createEntityWithComponents([TransformComponent(), RigidBody3DComponent(bodyType: Body3DType.static)]);
      crate.getComponent<RigidBody3DComponent>()!.linearVelocity.setValues(5, 0, 0);
      world.update(1 / 60); // how fast it came in
      CollisionEnter3DEvent hit() => CollisionEnter3DEvent(
        entityA: crate,
        entityB: wall,
        point: Vector3(2, -0.5, 0),
        normal: Vector3(1, 0, 0),
      );
      world.events.fire(hit());
      world.events.fire(hit()); // straight after: settling, not a new knock
      final knocks = audio.played.where((p) => p.path == GameSounds.impact).toList();
      expect(knocks, hasLength(1));
      expect(knocks.single.volume, closeTo(4 / 6, 1e-9));
      expect(knocks.single.at!.x, 2);

      crate.getComponent<RigidBody3DComponent>()!.linearVelocity.setValues(0.5, 0, 0);
      seconds(0.5);
      world.events.fire(hit()); // too slow to hear
      expect(audio.played.where((p) => p.path == GameSounds.impact), hasLength(1));
    });
  });

  group('the player\'s steps, on its model', () {
    late Engine engine;
    late GpuModel model;
    late _RecordingAudio audio;
    late ThirdPersonControllerComponent control;
    late AnimationPlayerComponent player;
    late AnimatorComponent animator;

    setUp(() async {
      final graphics = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(config: EngineConfig(services: [graphics], extensions: [ThirdPersonKit.extension]));
      await engine.initialize();
      addTearDown(engine.dispose);
      await graphics.models.load(_player);
      model = graphics.models.get(_player)!;
      audio = _RecordingAudio();
      control = (await _playerController())..isGrounded = true;
      player = AnimationPlayerComponent(clip: 'idle');
      animator = AnimatorComponent(graphPath: 'assets/animators/player.animator.json');
      engine.world
        ..addSystem(AnimatorSystem())
        ..addSystem(GameAudioSystem(audio));
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _player),
        player,
        animator,
        control,
      ], name: 'Player');
      // The graph loads from the bundle.
      for (var i = 0; i < 200 && animator.currentState.isEmpty; i++) {
        engine.world.update(1 / 60);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(animator.currentState, 'Move');
    });

    // Each step heard over the next [s] seconds: when, from now, and how far
    // through its cycle the player's walk was.
    List<({double t, double phase})> walk(double s) {
      final heard = <({double t, double phase})>[];
      for (var i = 1; i <= (s * 60).round(); i++) {
        final before = audio.played.length;
        engine.world.update(1 / 60);
        if (audio.played.skip(before).any((p) => GameSounds.footsteps.contains(p.path))) {
          heard.add((t: i / 60, phase: player.phase));
        }
      }
      return heard;
    }

    void moving(double speed) => control.planarVelocity.setValues(0, 0, speed);

    test('its feet land as each walking clip starts, the left, and half way through, the right', () {
      // The ankle, model axes (+Z ahead), [t] seconds into [clip].
      double ahead(String clip, String foot, double t) {
        final pose = Pose.rest(model.data);
        model.clips[clip]!.sample(t, pose);
        final nodes = Float32List(model.data.nodes.length * 16);
        model.skeleton.evaluate(pose, nodes);
        return nodes[model.data.nodes.indexWhere((n) => n.name == foot) * 16 + 14];
      }

      for (final clip in ['walk', 'run']) {
        final length = model.clips[clip]!.duration;
        // A heel lands as its foot starts back with the ground under it:
        // after it is furthest ahead (a run's reaches past where it lands,
        // and is drawn back to it more slowly), the first moment it goes
        // back at three quarters of its fastest.
        double landing(String foot) {
          const n = 240;
          final z = [for (var i = 0; i < n; i++) ahead(clip, foot, length * i / n)];
          double back(int i) => z[i % n] - z[(i + 1) % n];
          var furthest = 0, fastest = 0.0;
          for (var i = 0; i < n; i++) {
            if (z[i] > z[furthest]) furthest = i;
            fastest = math.max(fastest, back(i));
          }
          var i = furthest;
          while (back(i) < 0.75 * fastest) {
            i++;
          }
          return i % n / n;
        }

        final left = landing('Foot.L'), right = landing('Foot.R');
        expect(math.min(left, 1 - left), lessThan(0.03), reason: '$clip: the left heel lands as it starts');
        expect(right, closeTo(0.5, 0.03), reason: '$clip: the right half way through');
      }
    });

    test('a step as each foot lands — walking, running, between, crouched — as long as the clip\'s step', () {
      for (final (speed, crouching) in [
        (1.2, false),
        (control.walkSpeed, false),
        (2.4, false),
        (3.25, false),
        (control.sprintSpeed, false),
        (0.415, true),
        (control.crouchSpeed, true),
      ]) {
        final how = '${crouching ? 'crouched' : 'standing'} at $speed m/s';
        control.isCrouching = crouching;
        moving(speed);
        walk(0.5); // into its state, and faded in
        expect(animator.currentState, crouching ? 'Crouch' : 'Move', reason: how);
        final cycle = player.duration;
        // Long enough for four steps, however slow.
        final steps = walk(math.max(3, 2.5 * cycle));
        expect(steps.length, greaterThanOrEqualTo(4), reason: how);
        for (final (i, step) in steps.indexed) {
          // Heard as the cycle passed a heel landing: 0, the left, or a
          // half, the right — in the step it did.
          expect((step.phase * 2) % 1, lessThan(2 / 60 / cycle + 1e-9), reason: '$how: step $i at phase ${step.phase}');
          if (i == 0) continue;
          expect(step.t - steps[i - 1].t, closeTo(cycle / 2, 1 / 60 + 1e-9), reason: '$how: step $i');
          expect((step.phase * 2).floor(), isNot((steps[i - 1].phase * 2).floor()), reason: '$how: left, right, left');
        }
        // A step of the clip: what the system goes by without one.
        final length = GameAudioSystem.stepLength(speed, crouching: crouching);
        expect(speed * cycle / 2, closeTo(length, 0.02 * length), reason: how);
      }
    });

    test('the first step soon after setting off, wherever the standing player\'s cycle is', () {
      for (final standing in [0.25, 0.6, 0.95, 1.3, 1.65]) {
        moving(0);
        expect(walk(standing), isEmpty, reason: 'standing');
        moving(control.walkSpeed);
        final steps = walk(1);
        // Within half a cycle of the walk, and a step for the animator to
        // see it set off.
        expect(steps.first.t, lessThanOrEqualTo(player.duration / 2 + 2 / 60), reason: 'after standing ${standing}s');
      }
    });

    test('no step while a jump winds up on the ground, however long it is held', () {
      moving(control.walkSpeed);
      expect(walk(1), isNotEmpty);
      control.isJumping = true;
      expect(walk(1), isEmpty, reason: 'its jump played through, on the ground and moving');
      expect(animator.currentState, 'Jump');
    });
  });
}

const _player = 'assets/models/player.glb';

/// The player's controller with its speeds and wind-up as level_01 saves them.
Future<ThirdPersonControllerComponent> _playerController() async {
  final json = jsonDecode(await rootBundle.loadString('assets/scenes/level_01.scene.json')) as Map<String, dynamic>;
  for (final entity in (json['entities'] as List).cast<Map<String, dynamic>>()) {
    for (final c in ((entity['components'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (c['type'] != 'ThirdPersonControllerComponent') continue;
      final fields = (c['fields'] as Map).cast<String, dynamic>();
      final defaults = ThirdPersonControllerComponent();
      double field(String name, double fallback) => (fields[name] as num?)?.toDouble() ?? fallback;
      return ThirdPersonControllerComponent(
        walkSpeed: field('walkSpeed', defaults.walkSpeed),
        sprintSpeed: field('sprintSpeed', defaults.sprintSpeed),
        crouchSpeed: field('crouchSpeed', defaults.crouchSpeed),
        jumpDelay: field('jumpDelay', defaults.jumpDelay),
      );
    }
  }
  throw StateError('no player in level_01');
}
