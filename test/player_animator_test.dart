// The player's animator graph on its model: every clip the model has is
// played, and every clip it plays is in the model; the walk and the run are
// played so the feet keep up with the character (measured on the model's own
// planted sole); the jumps' take-offs leave the ground as the controller's
// wind-up ends; and the states follow the controller — standing to walking
// to running by speed, crouched while crouching, a jump's take-off, rise,
// fall and landing (or a fall off an edge), one jump then the other, winded
// standing after a sprint, dejected when put back after a fall. Its combo set fits the model
// — every strike a clip of its length, starting and ending in the guard —
// and the strikes follow the combat: a chain of five punches, each on its
// trigger and landing at its hit, then the guard, settling into a bounce,
// then moving again. The dodges and the flinch fit the model: each clip as
// long as the game has it, held a little less, the flinch and the weave on
// the spot, and the hop back's feet planted when the game moves the player
// by its travel; and the graph plays them from anywhere, into the guard.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, Pose, rendererNullShaders;
import 'package:just_third_person_template/game/game_components.dart' show FightMove, FightMoves, PlayerMood3DSystem;

const _player = 'assets/models/player.glb';
const _graph = 'assets/animators/player.animator.json';
const _combos = 'assets/models/player.combos.json';

// The scenes the player is in, each with its own controller.
const _scenes = ['level_01', 'level_02', 'showcase_3d'];

// How fast the walk's and the run's planted feet go back, played as
// authored (m/s): what tool/make_level.dart times them by.
const _walkFeet = 1.82, _runFeet = 5.96;

// The clips' lengths, frames at 30 fps.
const _walkLength = 31 / 30, _runLength = 19 / 30;

/// The fields saved on the player's controller in [scene].
Future<Map<String, dynamic>> _controllerIn(String scene) async {
  final json = jsonDecode(await rootBundle.loadString('assets/scenes/$scene.scene.json')) as Map<String, dynamic>;
  for (final entity in (json['entities'] as List).cast<Map<String, dynamic>>()) {
    for (final c in ((entity['components'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
      if (c['type'] == 'ThirdPersonControllerComponent') return (c['fields'] as Map).cast<String, dynamic>();
    }
  }
  throw StateError('no player in $scene');
}

/// The player's jump wind-up in [scene]: its Player's controller's jumpDelay.
Future<double> _jumpDelayIn(String scene) async =>
    ((await _controllerIn(scene))['jumpDelay'] as num?)?.toDouble() ?? ThirdPersonControllerComponent().jumpDelay;

/// The player's controller as [scene] saves it: its speeds.
Future<ThirdPersonControllerComponent> _playerIn(String scene) async {
  final fields = await _controllerIn(scene);
  double speed(String name, double fallback) => (fields[name] as num?)?.toDouble() ?? fallback;
  final defaults = ThirdPersonControllerComponent();
  return ThirdPersonControllerComponent(
    walkSpeed: speed('walkSpeed', defaults.walkSpeed),
    sprintSpeed: speed('sprintSpeed', defaults.sprintSpeed),
    crouchSpeed: speed('crouchSpeed', defaults.crouchSpeed),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D graphics;
  late AnimatorGraph graph;
  late ComboSet combos;

  setUp(() async {
    graphics = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(config: EngineConfig(services: [graphics], extensions: [ThirdPersonKit.extension]));
    await engine.initialize();
    await graphics.models.load(_player);
    graph = AnimatorGraph.parse(await rootBundle.loadString(_graph));
    combos = ComboSet.parse(await rootBundle.loadString(_combos));
  });
  tearDown(() => engine.dispose());

  GpuModel model() => graphics.models.get(_player)!;

  // Every node's place in the model, [t] seconds into [clip].
  Float32List posed(String clip, double t) {
    final m = model();
    final pose = Pose.rest(m.data);
    m.clips[clip]!.sample(t, pose);
    final nodes = Float32List(m.data.nodes.length * 16);
    m.skeleton.evaluate(pose, nodes);
    return nodes;
  }

  // A foot's sole — [side] 'L' or 'R' — in the model's own axes (+Y up, +Z
  // ahead), [t] seconds into [clip]: the underside of the foot — the
  // vertices skinned mostly to the foot or its toes that are within 1.4 cm
  // of its lowest as it stands at rest — gone with the joints they are
  // weighted to.
  List<({double y, double z})> sole(String clip, double t, String side) {
    final data = model().data;
    final nodes = posed(clip, t);
    final points = <({double y, double z})>[];
    for (var n = 0; n < data.nodes.length; n++) {
      final mesh = data.nodes[n].mesh, skinIndex = data.nodes[n].skin;
      if (mesh == null || skinIndex == null) continue;
      final skin = data.skins[skinIndex];
      final foot = {
        for (var j = 0; j < skin.joints.length; j++)
          if ({'Foot.$side', 'Toes.$side'}.contains(data.nodes[skin.joints[j]].name)) j,
      };
      bool onFoot(List<double> s, int w) {
        var heaviest = 0;
        for (var k = 1; k < 4; k++) {
          if (s[w + 4 + k] > s[w + 4 + heaviest]) heaviest = k;
        }
        return foot.contains(s[w + heaviest].toInt());
      }

      var bottom = double.infinity;
      for (final p in data.meshes[mesh].primitives) {
        final v = p.vertices, s = p.skin!;
        for (var i = 0, w = 0; i < v.length; i += kVertexFloats, w += kSkinFloats) {
          if (onFoot(s, w)) bottom = math.min(bottom, v[i + 1]);
        }
      }
      // The second and third rows (Y, Z) of each joint's skinning matrix,
      // column-major.
      final rows = Float64List(skin.joints.length * 8);
      for (var j = 0; j < skin.joints.length; j++) {
        final o = skin.joints[j] * 16, b = j * 16;
        for (var r = 0; r < 2; r++) {
          for (var c = 0; c < 4; c++) {
            var x = 0.0;
            for (var k = 0; k < 4; k++) {
              x += nodes[o + k * 4 + 1 + r] * skin.inverseBindMatrices[b + c * 4 + k];
            }
            rows[j * 8 + r * 4 + c] = x;
          }
        }
      }
      for (final p in data.meshes[mesh].primitives) {
        final v = p.vertices, s = p.skin!;
        for (var i = 0, w = 0; i < v.length; i += kVertexFloats, w += kSkinFloats) {
          if (v[i + 1] > bottom + 0.014 || !onFoot(s, w)) continue;
          var y = 0.0, z = 0.0;
          for (var k = 0; k < 4; k++) {
            final weight = s[w + 4 + k];
            if (weight == 0) continue;
            final r = s[w + k].toInt() * 8;
            y += weight * (rows[r] * v[i] + rows[r + 1] * v[i + 1] + rows[r + 2] * v[i + 2] + rows[r + 3]);
            z += weight * (rows[r + 4] * v[i] + rows[r + 5] * v[i + 1] + rows[r + 6] * v[i + 2] + rows[r + 7]);
          }
          points.add((y: y, z: z));
        }
      }
    }
    return points;
  }

  // How fast [clip]'s planted feet go back, played as authored: from each
  // frame to the next while a sole touches the ground, how far the point it
  // rests on (its lowest) moves back, per second, one a step; between [from]
  // and [to] seconds when given, and [moved] metres back (the character's
  // own travel by then) taken off where the feet are.
  List<double> plantedSpeeds(String clip, {double? from, double? to, double Function(double t)? moved}) {
    const fps = 30, touch = 0.014;
    final frames = (model().clips[clip]!.duration * fps).round();
    double back(int f) => moved?.call(f / fps) ?? 0;
    final speeds = <double>[];
    for (final side in const ['L', 'R']) {
      final soles = [for (var f = 0; f <= frames; f++) sole(clip, f / fps, side)];
      for (var f = 1; f <= frames; f++) {
        if (from != null && f / fps < from || to != null && (f - 1) / fps > to) continue;
        final a = soles[f - 1], b = soles[f];
        var rests = -1;
        for (var i = 0; i < a.length; i++) {
          if (a[i].y >= touch || b[i].y >= touch) continue;
          if (rests < 0 || a[i].y + b[i].y < a[rests].y + b[rests].y) rests = i;
        }
        if (rests >= 0) speeds.add(((a[rests].z - back(f - 1)) - (b[rests].z - back(f))) * fps);
      }
    }
    expect(speeds, isNotEmpty, reason: '$clip: the feet touch the ground');
    return speeds..sort();
  }

  double median(List<double> sorted) {
    final m = sorted.length ~/ 2;
    return sorted.length.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
  }

  // How fast [clip]'s planted feet go back, played as authored: the median,
  // both feet. The foot rolls heel to toe over the point it rests on, which
  // stays on the ground, so it goes back with the ground under the foot.
  double planted(String clip) => median(plantedSpeeds(clip));

  test('the graph is sound, plays every clip of the model, and every clip it plays is in the model', () {
    expect(graph.validate(), isEmpty);
    expect(graph.atlasPath, _player);
    final clips = {
      for (final s in graph.states)
        if (s.blend == null) s.clipName else ...s.blend!.motions.map((m) => m.clip),
    };
    // It stands, walks (crouched too), runs and jumps with these; gets its
    // breath back, hangs its head, and bounces in its guard with these.
    const moving = {'idle', 'walk', 'run'};
    const moods = {'winded', 'dejected', 'combat_bounce'};
    // Its two jumps, each in four parts.
    final jumps = {for (final v in [1, 2]) for (final part in ['takeoff', 'rise', 'fall', 'land']) 'jump_${part}_$v'};
    // Its dodges, and its flinch from a blow.
    const fighting = {'dodge', 'dodge_back', 'hit'};
    expect(clips, {...moving, ...moods, ...jumps, ...fighting, combos.guard, ...combos.strikes.keys});
    // And waves through its right arm.
    final waves = {for (final l in graph.layers) ...l.machine.states.map((s) => s.clipName)};
    expect(waves, {'hand_raise'});
    expect(model().clips.keys.toSet(), {...clips, ...waves}, reason: 'every clip the player came with is played');
    final lengths = {for (final c in moving) c: model().clips[c]?.duration};
    expect(lengths, {'idle': closeTo(10.0, 1e-3), 'walk': closeTo(_walkLength, 1e-3), 'run': closeTo(_runLength, 1e-3)});
  });

  test('the dodges and the flinch fit the model: on the spot, or the hop back moved by its travel', () {
    for (final FightMove move in [FightMoves.flinch, FightMoves.weave, FightMoves.hopBack]) {
      expect(model().clips[move.clip]?.duration, closeTo(move.seconds, 1e-3), reason: '${move.clip}: as long as the game has it');
      expect(move.hold, inExclusiveRange(0.5, move.seconds), reason: '${move.clip}: held a little less');
    }
    // The flinch and the weave on the spot: their planted feet stay put.
    for (final move in [FightMoves.flinch, FightMoves.weave]) {
      expect(planted(move.clip).abs(), lessThan(0.02), reason: '${move.clip}: on the spot');
    }
    // The hop back is in place, its travel taken out: played as the game
    // moves the player — back by its travel — the feet on the ground stay
    // where they are, through the hop and the steps after it.
    final hop = FightMoves.hopBack;
    expect(hop.travel, closeTo(2.34, 0.05));
    expect(hop.travelEnd, lessThanOrEqualTo(hop.hold));
    final moved = plantedSpeeds(hop.clip, from: hop.travelStart, to: hop.travelEnd, moved: hop.travelledAt);
    final still = plantedSpeeds(hop.clip, from: hop.travelStart, to: hop.travelEnd);
    final slip = median([for (final v in moved) v.abs()]..sort());
    expect(slip, lessThan(0.15), reason: 'the planted feet stay put as the player is moved back');
    expect(median([for (final v in still) v.abs()]..sort()), greaterThan(4 * slip), reason: 'and slide without the travel: it is in place');
  });

  test('the combo set fits the model: every strike a clip of its length, starting and ending in the guard', () {
    expect(combos.validate(), isEmpty);
    expect(combos.guard, 'combat_idle');
    expect(model().clips['combat_idle']?.duration, closeTo(75 / 30, 1e-3));
    // Five strikes a chain: jab, cross, hook and two elbows; a high kick,
    // a left high kick, a low kick, a body kick and a head kick.
    expect(combos.chains, {
      'punch_combo': ['punch_1', 'punch_2', 'punch_3', 'punch_4', 'punch_5'],
      'kick_combo': ['kick_1', 'kick_2', 'kick_3', 'kick_4', 'kick_5'],
    });
    // The player's combat uses these chains.
    final combat = ThirdPersonCombatComponent();
    expect(combos.chains.keys, containsAll([combat.punchChain, combat.kickChain]));

    // Where every node of the body is, model space.
    List<double> at(String clip, double t) {
      final nodes = posed(clip, t);
      return [for (var n = 0; n < nodes.length ~/ 16; n++) ...[nodes[n * 16 + 12], nodes[n * 16 + 13], nodes[n * 16 + 14]]];
    }

    double apart(List<double> a, List<double> b) {
      var most = 0.0;
      for (var i = 0; i < a.length; i += 3) {
        final dx = a[i] - b[i], dy = a[i + 1] - b[i + 1], dz = a[i + 2] - b[i + 2];
        most = math.max(most, math.sqrt(dx * dx + dy * dy + dz * dz));
      }
      return most;
    }

    final guard = at('combat_idle', 0);
    for (final (chain, names) in combos.chains.entries.map((e) => (e.key, e.value))) {
      for (final (i, name) in names.indexed) {
        final strike = combos.strikes[name]!;
        expect(model().clips[name]?.duration, closeTo(strike.duration, 1e-3), reason: name);
        expect(strike.hit, inExclusiveRange(0, strike.duration), reason: name);
        expect(strike.then, combos.guard, reason: name);
        final last = i == names.length - 1;
        expect(strike.next, last ? isNull : names[i + 1], reason: '$chain: $name');
        if (!last) {
          final window = strike.comboWindow!;
          expect(window.open, lessThan(window.close), reason: name);
          expect(window.close, lessThanOrEqualTo(strike.duration), reason: name);
        }
        // From the guard and back to it: no part of the body more than
        // 2 cm from it.
        expect(apart(at(name, 0), guard), lessThan(0.02), reason: '$name starts in the guard');
        expect(apart(at(name, strike.duration), guard), lessThan(0.02), reason: '$name ends in the guard');
      }
    }
  });

  test('each walk and run plays so its planted foot keeps up with the character', () async {
    // How fast the walk's and the run's planted feet go back, played as
    // authored, measured on the soles.
    final feet = {'walk': planted('walk'), 'run': planted('run')};
    expect(feet['walk'], closeTo(_walkFeet, 0.03 * _walkFeet));
    expect(feet['run'], closeTo(_runFeet, 0.03 * _runFeet));

    var motions = 0;
    for (final state in graph.states) {
      for (final m in state.blend?.motions ?? const <AnimatorBlendMotion>[]) {
        final travel = feet[m.clip];
        if (travel == null) continue;
        motions++;
        // At its threshold the character moves at threshold m/s; the clip at
        // its speed moves the planted foot at travel × speed.
        expect(travel * m.speed, closeTo(m.threshold, 0.03 * m.threshold), reason: '${state.name}: ${m.clip} at ${m.threshold} m/s');
      }
    }
    expect(motions, 5, reason: 'the walk at two rates and the run standing, the walk at two crouched');

    // Timed for the player's own speeds, the same in every scene: walking with
    // the walk and sprinting with the run, the top of each tree.
    final players = [for (final scene in _scenes) await _playerIn(scene)];
    final control = players.first;
    expect(players.map((c) => (c.walkSpeed, c.sprintSpeed, c.crouchSpeed)), everyElement((control.walkSpeed, control.sprintSpeed, control.crouchSpeed)));
    final move = graph.stateNamed('Move')!.blend!.motions;
    double top(String state) => graph.stateNamed(state)!.blend!.motions.map((m) => m.threshold).reduce((a, b) => a > b ? a : b);
    expect(move.firstWhere((m) => m.threshold == control.walkSpeed).clip, 'walk');
    expect(move.firstWhere((m) => m.threshold == control.sprintSpeed).clip, 'run');
    expect(top('Move'), control.sprintSpeed);
    expect(top('Crouch'), control.crouchSpeed);
  });

  test("each jump's take-off leaves the ground as the controller's wind-up ends", () async {
    // Its wind-up, the same in every scene it is in.
    final delays = [for (final scene in _scenes) await _jumpDelayIn(scene)];
    expect(delays, everyElement(delays.first));
    expect(delays.first, greaterThan(0));
    // The jump's four parts play once each, one of the two jumps or the other.
    for (final (state, part) in const [('Jump', 'takeoff'), ('Rise', 'rise'), ('Fall', 'fall'), ('Land', 'land')]) {
      final s = graph.stateNamed(state)!;
      expect(s.loop, isFalse, reason: state);
      expect(s.blend!.parameter, 'jumpVariant', reason: state);
      expect(s.blend!.motions.map((m) => (m.clip, m.threshold, m.speed)), [('jump_${part}_1', 0, 1), ('jump_${part}_2', 1, 1)], reason: state);
    }
    // Both soles off the ground (above where they touch it) as the wind-up
    // ends, within a frame of the clip.
    double leaves(String clip) {
      final length = model().clips[clip]!.duration;
      for (var f = 0; f <= (length * 120).round(); f++) {
        final t = f / 120;
        final lowest = [...sole(clip, t, 'L'), ...sole(clip, t, 'R')].map((p) => p.y).reduce(math.min);
        if (lowest > 0.014) return t;
      }
      return double.infinity;
    }

    for (final clip in ['jump_takeoff_1', 'jump_takeoff_2']) {
      expect(leaves(clip), closeTo(delays.first, 1 / 30 + 1 / 120), reason: clip);
      expect(model().clips[clip]!.duration, greaterThan(delays.first), reason: '$clip goes on into the air');
    }
  });

  test('the states follow the controller: speed, crouching, leaving the ground and landing', () async {
    engine.world.addSystem(AnimatorSystem());
    final control = (await _playerIn('level_01'))..isGrounded = true;
    final playerEntity = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _player),
      AnimationPlayerComponent(clip: 'idle'),
      AnimatorComponent(graphPath: _graph),
      control,
    ], name: 'Player');
    final player = playerEntity.getComponent<AnimationPlayerComponent>()!;
    final animator = playerEntity.getComponent<AnimatorComponent>()!;
    void step([int frames = 1]) {
      for (var i = 0; i < frames; i++) {
        engine.world.update(1 / 60);
      }
    }

    void moving(double speed) => control.planarVelocity.setValues(0, 0, speed);

    // The graph loads from the bundle.
    for (var i = 0; i < 200 && animator.currentState.isEmpty; i++) {
      step();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    step();
    expect(animator.currentState, 'Move');
    expect(player.blendClips, ['idle', 'walk', 'walk', 'run']);
    expect(player.blendWeights, [1, 0, 0, 0], reason: 'standing');

    moving(1.2);
    step();
    expect(player.blendWeights, [0, 1, 0, 0], reason: 'walking slowly: the walk, slowed down');
    moving(control.walkSpeed);
    step(2);
    expect(player.blendWeights, [0, 0, 1, 0], reason: 'walking at its walking speed: the walk, a little faster');
    // One cycle of the walk covers what its feet do: two steps, at speed.
    expect(control.walkSpeed * player.duration, closeTo(_walkFeet * _walkLength, 0.02));
    moving(control.sprintSpeed);
    step(2);
    expect(player.blendWeights, [0, 0, 0, 1], reason: 'sprinting: the run');
    expect(control.sprintSpeed * player.duration, closeTo(_runFeet * _runLength, 0.04));
    // Half way, the walk and the run half each, in step: one cycle is half
    // of each one's.
    moving((control.walkSpeed + control.sprintSpeed) / 2);
    step(2);
    expect(player.blendWeights[2], closeTo(0.5, 1e-9));
    expect(player.blendWeights[3], closeTo(0.5, 1e-9));
    final walking = graph.stateNamed('Move')!.blend!.motions[2], running = graph.stateNamed('Move')!.blend!.motions[3];
    expect(player.duration, closeTo(_walkLength / walking.speed / 2 + _runLength / running.speed / 2, 1e-3));

    // Crouching, moving at the crouching speed.
    control.isCrouching = true;
    moving(control.crouchSpeed);
    step();
    expect(animator.currentState, 'Crouch');
    expect(player.isFading, isTrue, reason: 'crossfaded');
    expect(player.blendClips, ['idle', 'walk', 'walk']);
    expect(player.blendWeights, [0, 0, 1]);
    step();
    expect(control.crouchSpeed * player.duration, closeTo(_walkFeet * _walkLength, 0.02));
    moving(0);
    step();
    expect(player.blendWeights, [1, 0, 0], reason: 'crouched, still');

    // A jump from the crouch: the controller stands it up; winding up on
    // the ground, its take-off plays, once through — the first jump's.
    control
      ..isCrouching = false
      ..isJumping = true;
    step();
    expect(animator.currentState, 'Jump');
    expect(player.blendClips, ['jump_takeoff_1', 'jump_takeoff_2']);
    expect(player.blendWeights, [1, 0]);
    expect(player.playingLoop, isFalse);

    // Off the ground going up: its rise. (Nothing here moves a body, so the
    // vertical speed is set as the game's binding would.)
    final parameters = animator.parameters;
    control.isGrounded = false;
    parameters['verticalSpeed'] = 4.0;
    step();
    expect(animator.currentState, 'Rise');
    step(20);
    expect(animator.currentState, 'Rise', reason: 'still going up');
    // Over the top: its fall.
    parameters['verticalSpeed'] = -0.5;
    step();
    expect(animator.currentState, 'Fall');
    expect((player.blendClips.first, player.playingLoop), ('jump_fall_1', false));

    // Down, still: the landing, then standing once it is through.
    control
      ..isGrounded = true
      ..isJumping = false;
    parameters['verticalSpeed'] = 0.0;
    step();
    expect(animator.currentState, 'Land');
    step((model().clips['jump_land_1']!.duration * 60).round() + 30);
    expect(animator.currentState, 'Move');

    // The second jump, landed moving: straight on moving, no landing.
    parameters['jumpVariant'] = 1.0;
    control.isJumping = true;
    step();
    expect(animator.currentState, 'Jump');
    expect(player.blendWeights, [0, 1], reason: 'the second jump');
    control.isGrounded = false;
    parameters['verticalSpeed'] = 4.0;
    step();
    expect(animator.currentState, 'Rise');
    moving(control.walkSpeed);
    control
      ..isGrounded = true
      ..isJumping = false;
    parameters['verticalSpeed'] = 0.0;
    step();
    expect(animator.currentState, 'Move');

    // Off an edge, not jumping: its fall; landing with crouch held, crouched.
    moving(0);
    control.isGrounded = false;
    step();
    expect(animator.currentState, 'Fall');
    control
      ..isGrounded = true
      ..isCrouching = true;
    step();
    expect(animator.currentState, 'Crouch');

    // Standing up.
    control.isCrouching = false;
    step();
    expect(animator.currentState, 'Move');
  });

  test('the strikes follow the combat: the punch chain on its triggers, landing at their hits, the guard, moving again', () async {
    final combatSystem = ThirdPersonCombatSystem();
    engine.world
      ..addSystem(combatSystem)
      ..addSystem(AnimatorSystem());
    final control = ThirdPersonControllerComponent()..isGrounded = true;
    // Its guard kept as long as the scenes keep it.
    final combat = ThirdPersonCombatComponent(combosPath: _combos, guardTime: 4);
    final input = InputComponent();
    final playerEntity = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _player),
      AnimationPlayerComponent(clip: 'idle'),
      AnimatorComponent(graphPath: _graph),
      control,
      combat,
      input,
    ], name: 'Player');
    final player = playerEntity.getComponent<AnimationPlayerComponent>()!;
    final animator = playerEntity.getComponent<AnimatorComponent>()!;
    // When each strike started and landed, in steps' time.
    var now = 0.0;
    String? playing;
    final started = <String, double>{};
    final hits = <(String, double)>[];
    engine.world.events.on<StrikeHit3DEvent>((e) => hits.add((e.strike.name, now)));
    void step([int frames = 1]) {
      for (var i = 0; i < frames; i++) {
        now += 1 / 60;
        engine.world.update(1 / 60);
        input.pressed.clear();
        final name = combat.strike?.name;
        if (name != null && name != playing) started[name] = now;
        playing = name;
      }
    }

    void press(String action) {
      input.pressed.add(action);
      step();
    }

    // Steps until the strike playing has gone [seconds] in.
    void stepTo(double seconds) {
      while (combat.isStriking && combat.strikeTime < seconds - 1e-9) {
        step();
      }
    }

    // Steps until [name] is over: the next strike, or none.
    void stepPast(String name) {
      while (combat.strike?.name == name) {
        step();
      }
    }

    // The graph and the combo set load from the bundle.
    for (var i = 0; i < 200 && (animator.currentState.isEmpty || combatSystem.combosAt(_combos) == null); i++) {
      step();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(animator.currentState, 'Move');

    // The punch chain, each next punch pressed for in the last one's window.
    final punches = combos.chains[combat.punchChain]!;
    press('punch');
    for (final name in punches) {
      expect(animator.currentState, name);
      expect((player.playingClip, player.isBlending, player.playingLoop, player.playingSpeed), (name, false, false, 1.0));
      expect(combat.strike?.name, name);
      final strike = combos.strikes[name]!;
      final window = strike.comboWindow;
      if (window != null) {
        stepTo((window.open + window.close) / 2);
        press('punch');
        expect(combat.queued, strike.next);
      }
      stepPast(name);
    }
    expect(hits.map((h) => h.$1), punches);
    for (final (name, at) in hits) {
      expect(at - started[name]!, closeTo(combos.strikes[name]!.hit, 1 / 60 + 1e-9), reason: '$name lands at its hit');
    }

    // The last ends in the guard; kept a while, it settles into a bounce on
    // its toes, then the guard is dropped.
    expect(animator.currentState, 'Guard');
    expect((player.playingClip, player.playingLoop), ('combat_idle', true));
    expect(combat.inCombat, isTrue);
    step(90);
    expect(animator.currentState, 'Bounce');
    expect((player.playingClip, player.playingLoop), ('combat_bounce', true));
    expect(combat.inCombat, isTrue);
    step((combat.guardTime * 60).round() - 90 + 2);
    expect(combat.inCombat, isFalse);
    step();
    expect(animator.currentState, 'Move');

    // A kick with no press after it: one strike, then the guard.
    final kick = combos.chains[combat.kickChain]!.first;
    press('kick');
    expect(animator.currentState, kick);
    stepPast(kick);
    expect(animator.currentState, 'Guard');
    expect(hits.last.$1, kick);
  });

  group("the player's moods (PlayerMood3DSystem)", () {
    late ThirdPersonControllerComponent control;
    late AnimationPlayerComponent player;
    late AnimatorComponent animator;
    late Entity playerEntity;

    void step([int frames = 1]) {
      for (var i = 0; i < frames; i++) {
        engine.world.update(1 / 60);
      }
    }

    void moving(double speed) => control.planarVelocity.setValues(0, 0, speed);

    setUp(() async {
      engine.world
        ..addSystem(AnimatorSystem())
        ..addSystem(PlayerMood3DSystem());
      control = (await _playerIn('level_01'))..isGrounded = true;
      player = AnimationPlayerComponent(clip: 'idle');
      animator = AnimatorComponent(graphPath: _graph);
      playerEntity = engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _player),
        player,
        animator,
        control,
      ], name: 'Player');
      // The graph loads from the bundle.
      for (var i = 0; i < 200 && animator.currentState.isEmpty; i++) {
        step();
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      step();
      expect(animator.currentState, 'Move');
    });

    test('stopped after a sprint, it gets its breath back, then stands as before', () {
      moving(control.sprintSpeed);
      step(((PlayerMood3DSystem.sprintToWind + 0.2) * 60).round());
      expect(animator.currentState, 'Move', reason: 'sprinting');
      moving(0);
      step(2);
      expect(animator.currentState, 'Winded');
      step(30);
      expect((player.playingClip, player.isBlending, player.playingLoop), ('winded', false, true));
      step((PlayerMood3DSystem.windedFor * 60).round());
      expect(animator.currentState, 'Move', reason: 'its breath back');
    });

    test('winded, it walks off at once; a short dash does not wind it', () {
      moving(control.sprintSpeed);
      step(((PlayerMood3DSystem.sprintToWind + 0.2) * 60).round());
      moving(0);
      step(10);
      expect(animator.currentState, 'Winded');
      moving(control.walkSpeed);
      step(2);
      expect(animator.currentState, 'Move');

      moving(0);
      step(60);
      moving(control.sprintSpeed);
      step(30);
      moving(0);
      step(10);
      expect(animator.currentState, 'Move', reason: 'half a second of sprinting');
    });

    test('put back after a fall, it hangs its head once through, or until it moves off', () {
      engine.world.events.fire(PlayerRespawn3DEvent(playerEntity, Vector3.zero()));
      step();
      expect(animator.currentState, 'Dejected');
      step(30);
      expect((player.playingClip, player.playingLoop), ('dejected', false));
      step((model().clips['dejected']!.duration * 60).round() + 30);
      expect(animator.currentState, 'Move', reason: 'once through');

      engine.world.events.fire(PlayerRespawn3DEvent(playerEntity, Vector3.zero()));
      step(10);
      expect(animator.currentState, 'Dejected');
      moving(control.walkSpeed);
      step(2);
      expect(animator.currentState, 'Move', reason: 'moved off');
    });

    test('put back in the air, it hangs its head once it lands', () {
      control.isGrounded = false;
      engine.world.events.fire(PlayerRespawn3DEvent(playerEntity, Vector3.zero()));
      step(5);
      expect(animator.currentState, 'Fall');
      control.isGrounded = true;
      step();
      expect(animator.currentState, 'Dejected');
    });

    test('it takes its two jumps in turn, the other as each lands', () {
      expect(animator.parameters['jumpVariant'], 0.0, reason: 'the first jump first');
      for (final next in [1.0, 0.0, 1.0]) {
        control.isJumping = true;
        step(2);
        control.isJumping = false;
        step(2);
        expect(animator.parameters['jumpVariant'], next);
      }
    });
  });
}
