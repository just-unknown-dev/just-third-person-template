// Writes the starting level, its play order and the player's animator graph:
// assets/scenes/level_01.scene.json, assets/scenes/scenes.json and
// assets/animators/player.animator.json. Components are saved through the
// engine's own definitions, so the files are exactly what the game and the
// editor read. Run it after changing it (it needs Flutter, hence the test
// runner):
//
//   flutter test tool/make_level.dart
//
// The level has been shaped in the editor since, and writing it again
// starts it over; to write only the animator graph:
//
//   flutter test tool/make_level.dart --plain-name "animator graph"
//
// Engine axes: metres, +Y down — so "up" is negative y. The ground's top
// is at y = 0; boxes are centred on their entity; the player stands on its
// feet.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';

final List<(String, List<Component>)> _entities = [];

void _add(String name, List<Component> components) => _entities.add((name, components));

/// A box of [size] standing on its bottom at [at] (its top [size].y above).
void _block(String name, Vector3 at, Vector3 size, {String model = 'block', bool moving = false, Vector3? travel}) {
  _add(name, [
    TransformComponent(position: Vector3(at.x, at.y - size.y / 2, at.z), scale: Vector3.copy(size)),
    ModelComponent(model: 'assets/models/$model.glb'),
    Collider3DComponent(size: Vector3(1, 1, 1)),
    if (moving) ...[
      RigidBody3DComponent(bodyType: Body3DType.kinematic),
      MovingPlatform3DComponent(travel: travel, speed: 2.5, wait: 1),
    ],
  ]);
}

void _coin(int i, Vector3 at) => _add('Coin $i', [
  TransformComponent(position: at),
  ModelComponent(model: 'assets/models/coin.glb', castShadows: false),
  Collider3DComponent(shape: Collider3DShape.sphere, radius: 0.35),
  RigidBody3DComponent(bodyType: Body3DType.kinematic, isSensor: true),
  Pickup3DComponent(),
  // Each a little higher: seven of the same loop at once would hum.
  _loop('coin_sparkle', volume: 0.35, pitch: 0.92 + 0.04 * i, near: 0.5, far: 7, muffle: 3000),
]);

/// A sound looping in 3-D where its entity is (assets/audio/[name].wav):
/// full within [near] metres, silent past [far], muffled down to [muffle] Hz
/// at [far]; [doppler] for something that moves.
AudioSourceComponent _loop(
  String name, {
  required double volume,
  double pitch = 1,
  required double near,
  required double far,
  double doppler = 0,
  double muffle = 0,
}) => AudioSourceComponent(
  clipPath: 'assets/audio/$name.wav',
  volume: volume,
  pitch: double.parse(pitch.toStringAsFixed(2)),
  loop: true,
  is3D: true,
  minDistance: near,
  maxDistance: far,
  dopplerLevel: doppler,
  farCutoff: muffle,
);

/// A rotation turning +Z to [direction].
Quaternion _facing(Vector3 direction) {
  final d = Vector3.copy(direction)..normalize();
  final forward = Vector3(0, 0, 1);
  final axis = forward.cross(d);
  final angle = math.acos(forward.dot(d).clamp(-1.0, 1.0));
  return axis.length < 1e-9 ? Quaternion.identity() : Quaternion.axisAngle(axis..normalize(), angle);
}

void _level() {
  _add('Ground', [
    TransformComponent(),
    ModelComponent(model: 'assets/models/ground.glb'),
    // Its top at y = 0: the box hangs below it (+Y is down).
    Collider3DComponent(size: Vector3(40, 1, 40), offset: Vector3(0, 0.5, 0)),
  ]);
  _add('Sun', [
    TransformComponent(position: Vector3(0, -12, 0))..setRotation(_facing(Vector3(0.35, 1, 0.55))),
    Light3DComponent(kind: Light3DKind.directional, intensity: 3.2, color: const Color(0xFFFFF4E0)),
  ]);
  _add('Sky', [EnvironmentComponent(fog: true, fogDensity: 0.012, fogStart: 25)]);
  // Heard the same everywhere: wind on the ambient channel, and music.
  _add('Ambience', [
    AudioSourceComponent(clipPath: 'assets/audio/wind.wav', volume: 0.35, loop: true, channel: AudioChannel.ambient),
  ]);
  _add('Music', [AudioStreamComponent(path: 'assets/audio/music.wav', volume: 0.3)]);

  _add('Player', [
    TransformComponent(),
    ModelComponent(model: 'assets/models/player.glb'),
    AnimationPlayerComponent(clip: 'idle'),
    AnimatorComponent(graphPath: 'assets/animators/player.animator.json'),
    CharacterBody3DComponent(),
    ThirdPersonControllerComponent(walkSpeed: _walkSpeed, sprintSpeed: _sprintSpeed, jumpDelay: _jumpDelay),
    ThirdPersonCombatComponent(combosPath: _combosPath, guardTime: _guardTime),
    InputComponent(),
    // The ears: at the player, facing like the camera — its own steps centred
    // and full, the world's sounds turning with the view.
    AudioListenerComponent(faceCamera: true),
  ]);
  _add('Camera', [
    TransformComponent(position: Vector3(0, -3, -6)),
    VirtualCameraComponent(
      follow: const EntityTarget.name('Player'),
      projection: CameraProjection.perspective,
      fieldOfView: math.pi / 3,
      nearClip: 0.1,
      farClip: 300,
    ),
    OrbitFollowComponent(distance: 6, pitch: -0.35, pivot: Vector3(0, -1.4, 0), damping: 0.05),
    ThirdPersonCameraComponent(),
    CameraCollision3DComponent(),
  ]);

  // Steps up to a ledge, a lift across the gap, an island beyond.
  for (var i = 0; i < 4; i++) {
    _block('Step ${i + 1}', Vector3(4, 0, 4 + i * 2.0), Vector3(2, 0.5 * (i + 1), 2));
  }
  _block('Ledge', Vector3(4, 0, 14), Vector3(6, 2.5, 6));
  _block('Lift', Vector3(-0.5, -2.1, 14), Vector3(3, 0.4, 3), model: 'platform', moving: true, travel: Vector3(-9, 0, 0));
  _entities.last.$2.add(_loop('lift_motor', volume: 0.55, near: 1.5, far: 25, doppler: 1, muffle: 1500));
  _block('Island', Vector3(-14, 0, 14), Vector3(6, 2.5, 6));
  _add('Checkpoint', [
    TransformComponent(position: Vector3(-14, -3.5, 16)),
    ModelComponent(model: 'assets/models/flag.glb'),
    Collider3DComponent(size: Vector3(1.5, 2, 1.5)),
    RigidBody3DComponent(bodyType: Body3DType.static, isSensor: true),
    Checkpoint3DComponent(order: 1),
  ]);
  for (final (i, at) in [
    Vector3(0, -1, 4),
    Vector3(0, -1, 7),
    Vector3(4, -1.6, 6),
    Vector3(4, -2.6, 10),
    Vector3(4, -3.5, 14),
    Vector3(-14, -3.5, 12),
    Vector3(-15, -3.5, 14),
  ].indexed) {
    _coin(i + 1, at);
  }
  _shapeGarden();
  // Crates to push about.
  for (final (i, at) in [Vector3(-3, -0.5, 3), Vector3(-3.4, -1.5, 3.2), Vector3(-4.5, -0.5, 4)].indexed) {
    _add('Crate ${i + 1}', [
      TransformComponent(position: at),
      ModelComponent(model: 'assets/models/crate.glb'),
      Collider3DComponent(),
      RigidBody3DComponent(mass: 15),
    ]);
  }
}

/// Behind where the player starts: the 3-D shapes, each with a collider
/// matching it — a ramp and stairs to climb (turned to rise away from the
/// start), an arch to walk through, a pillar, a hexagon to stand on, a cube
/// to push, a ball to roll and a glowing orb.
void _shapeGarden() {
  final turned = Quaternion.axisAngle(Vector3(0, 1, 0), math.pi);
  void solid(String name, Vector3 at, Primitive3DComponent shape, {Quaternion? rotation, RigidBody3DComponent? body}) => _add(name, [
    TransformComponent(position: at)..setRotation(rotation ?? Quaternion.identity()),
    shape,
    Collider3DComponent(shape: Collider3DShape.matchShape),
    body ?? RigidBody3DComponent(bodyType: Body3DType.static),
  ]);

  solid('Ramp', Vector3(9, -0.75, -8), Ramp3DComponent(width: 3, height: 1.5, depth: 4, color: const Color(0xFF8FB8DE)), rotation: turned);
  solid(
    'Stairs',
    Vector3(4.5, -0.75, -7.5),
    Stairs3DComponent(width: 3, height: 1.5, depth: 3, steps: 5, color: const Color(0xFFE0C097)),
    rotation: turned,
  );
  // Half a ring 2.6 m out: its feet on the ground, room under it to walk.
  solid('Arch', Vector3(-1, -1.3, -7), Arch3DComponent(radius: 2.6, thickness: 0.4, depth: 0.8, color: const Color(0xFFC9A0DC)));
  solid('Pillar', Vector3(-5.5, -1.5, -8), Cylinder3DComponent(radius: 0.5, height: 3, color: const Color(0xFFB0BEC5)));
  solid(
    'Hexagon',
    Vector3(-9.5, -0.2, -7),
    Polygon3DComponent(points: Polygon3DComponent.regular(6, 1.6), height: 0.4, color: const Color(0xFF81C784)),
  );
  solid(
    'Push Cube',
    Vector3(1.5, -0.4, -3.5),
    Cube3DComponent(width: 0.8, height: 0.8, depth: 0.8, color: const Color(0xFFFF8A65), roughness: 0.5),
    body: RigidBody3DComponent(mass: 10),
  );
  solid(
    'Ball',
    Vector3(-2.5, -0.35, -3.5),
    Sphere3DComponent(radius: 0.35, color: const Color(0xFF4FC3F7), metallic: 0.2, roughness: 0.3),
    body: RigidBody3DComponent(mass: 3, restitution: 0.4),
  );
  _add('Orb', [
    TransformComponent(position: Vector3(-9.5, -1.4, -7)),
    Sphere3DComponent(radius: 0.3, color: const Color(0xFFFFF59D), emission: const Color(0xFFFFE082), emissionStrength: 3),
    _loop('orb_hum', volume: 0.8, near: 1, far: 14, muffle: 1200),
  ]);
}

// How fast the player's feet travel back while planted, playing its walk and
// its run as authored (m/s, measured on the soles: `Assets/jge_default`'s
// player.hra.json, and test/player_animator_test.dart on the model). A clip moved
// at this speed times its playback rate doesn't skate. It walks, crouches
// with its walk slowed, and sprints with its run.
const _walkFeet = 1.82;
const _runFeet = 5.96;

// The player's speeds (ThirdPersonControllerComponent on the Player, in every scene),
// which the blend trees are timed for: it walks, sprints and walks crouched
// with the walk, each at its own rate. The crouch is the controller's
// default.
const _walkSpeed = 2.0;
const _sprintSpeed = 4.5;
const _crouchSpeed = 1.0;

// Slower than its walking speed (a stick pushed part way), the player walks
// with the walk slowed down, to this speed (m/s): long, unhurried steps,
// rather than its standing pose blended in. Crouched, the same below this.
const _strollSpeed = 1.2;
const _crouchStroll = 0.415;

// The player's wind-up: ThirdPersonControllerComponent.jumpDelay on the Player, in every
// scene. Its jumps' take-offs dip into a crouch and spring, their feet off
// the ground this long in (`Assets/jge_default/_tools/build_player.ps1`).
const _jumpDelay = 0.15;

// Landing slower than this (m/s) along the ground plays the landing; faster,
// the player goes straight on moving (the landing stays where it is).
const _landStill = 1.0;

// The player's strikes and their chains, beside its model.
const _combosPath = 'assets/models/player.combos.json';

// How long the player keeps its guard after a strike, standing still
// (ThirdPersonCombatComponent.guardTime on the Player, in every scene), and
// how far into its guard clip it starts to bounce on its toes.
const _guardTime = 4.0;
const _bounceAfter = 0.4;

/// [rate] to three places, as the graph keeps it.
double _rounded(double rate) => double.parse(rate.toStringAsFixed(3));

/// [clip] at [speed] m/s along the ground, played so that its feet, which
/// travel at [feet] when it plays as authored, keep up.
AnimatorBlendMotion _stride(String clip, double speed, double feet) =>
    AnimatorBlendMotion(clip: clip, threshold: speed, speed: _rounded(speed / feet));

/// The player's dodges and flinch: trigger and clip → its state, and the bool
/// that is true while it lasts.
const Map<String, (String, String)> _defenseMoves = {
  'dodge': ('Dodge', 'dodging'),
  'dodge_back': ('DodgeBack', 'dodging'),
  'hit': ('Hit', 'flinching'),
};

/// [part] (`takeoff`, `rise`, `fall` or `land`) of the player's two jumps, the
/// one `jumpVariant` picks: the first at 0, the second at 1.
AnimatorBlendTree _jumpPart(String part) => AnimatorBlendTree(
  parameter: 'jumpVariant',
  motions: [
    AnimatorBlendMotion(clip: 'jump_${part}_1', threshold: 0),
    AnimatorBlendMotion(clip: 'jump_${part}_2', threshold: 1),
  ],
);

/// The player's states, playing every clip it came with. On the ground,
/// standing to walking by speed, the walk sped up for its walk and slowed
/// below it, then its run for its sprint; crouched while crouch is held, the
/// walk slowed further. Every walk and run is timed so its stride matches the
/// controller's speed, so the feet keep up. A jump is one of its two jumps in
/// turn (`jumpVariant`, set by PlayerMood3DSystem), in four parts: its take-off
/// on the ground (the crouch and spring, the wind-up), its rise while going
/// up (`verticalSpeed`), its fall coming down or off an edge, and its landing
/// when it comes down still. Stopped after a sprint, it gets its breath back
/// (`winded`, set by PlayerMood3DSystem); put back after a fall, it hangs its
/// head (`dejected`).
///
/// Fighting, one state per strike of [combos], each played once on the
/// trigger of its name (ThirdPersonCombatComponent sets it as the strike starts, the
/// next of a chain as the last ends); when no strike follows, the guard
/// stance, which settles into a bounce on its toes, back to moving when the
/// player drops its guard.
///
/// Dodging and taking blows (PlayerDefense3DSystem sets them): a duck and
/// weave on `dodge`, a hop back on `dodge_back`, a flinch on `hit` (again
/// from a flinch, for a second blow); each from wherever the player is, into
/// its guard as `dodging` or `flinching` goes false.
AnimatorGraph _playerGraph(ComboSet combos) => AnimatorGraph(
  atlasPath: 'assets/models/player.glb',
  parameters: [
    const AnimatorParameter(name: 'planarSpeed', binding: 'planarSpeed'),
    const AnimatorParameter(name: 'grounded', type: AnimatorParameterType.bool, binding: 'grounded'),
    const AnimatorParameter(name: 'crouching', type: AnimatorParameterType.bool, binding: 'crouching'),
    const AnimatorParameter(name: 'jumping', type: AnimatorParameterType.bool, binding: 'jumping'),
    const AnimatorParameter(name: 'striking', type: AnimatorParameterType.bool, binding: 'striking'),
    const AnimatorParameter(name: 'inCombat', type: AnimatorParameterType.bool, binding: 'inCombat'),
    for (final strike in combos.strikes.keys) AnimatorParameter(name: strike, type: AnimatorParameterType.trigger),
    // Set by KnockDown3DSystem near a dummy: 1 waves, 0 doesn't.
    const AnimatorParameter(name: 'greet'),
    // Set by PlayerMood3DSystem: standing after a sprint; put back after a fall;
    // which jump next.
    const AnimatorParameter(name: 'winded', type: AnimatorParameterType.bool),
    const AnimatorParameter(name: 'dejected', type: AnimatorParameterType.trigger),
    const AnimatorParameter(name: 'jumpVariant'),
    // How fast it goes up, m/s (the game's binding, GameComponents).
    const AnimatorParameter(name: 'verticalSpeed', binding: 'verticalSpeed'),
    // Set by PlayerDefense3DSystem: a dodge or a flinch starting, and going on.
    for (final move in _defenseMoves.keys) AnimatorParameter(name: move, type: AnimatorParameterType.trigger),
    const AnimatorParameter(name: 'dodging', type: AnimatorParameterType.bool),
    const AnimatorParameter(name: 'flinching', type: AnimatorParameterType.bool),
  ],
  entry: 'Move',
  // A wave through the right arm alone (assets/masks/right_arm.bonemask.json,
  // in the model's space), over whatever the player is doing below.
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
      x: 0,
      y: 0,
      blend: AnimatorBlendTree(
        parameter: 'planarSpeed',
        motions: [
          const AnimatorBlendMotion(clip: 'idle', threshold: 0),
          _stride('walk', _strollSpeed, _walkFeet),
          _stride('walk', _walkSpeed, _walkFeet),
          _stride('run', _sprintSpeed, _runFeet),
        ],
      ),
    ),
    const AnimatorState(name: 'Winded', clip: 'winded', x: 0, y: -160),
    AnimatorState(
      name: 'Crouch',
      x: 0,
      y: 160,
      blend: AnimatorBlendTree(
        parameter: 'planarSpeed',
        motions: [
          const AnimatorBlendMotion(clip: 'idle', threshold: 0),
          _stride('walk', _crouchStroll, _walkFeet),
          _stride('walk', _crouchSpeed, _walkFeet),
        ],
      ),
    ),
    AnimatorState(name: 'Jump', loop: false, x: 260, y: 80, blend: _jumpPart('takeoff')),
    AnimatorState(name: 'Rise', loop: false, x: 260, y: 240, blend: _jumpPart('rise')),
    AnimatorState(name: 'Fall', loop: false, x: 260, y: 400, blend: _jumpPart('fall')),
    AnimatorState(name: 'Land', loop: false, x: 0, y: 400, blend: _jumpPart('land')),
    const AnimatorState(name: 'Dejected', clip: 'dejected', loop: false, x: 260, y: -160),
    AnimatorState(name: 'Guard', clip: combos.guard, x: 520, y: 80),
    const AnimatorState(name: 'Bounce', clip: 'combat_bounce', x: 520, y: 240),
    for (final (row, MapEntry(key: clip, value: (state, _))) in _defenseMoves.entries.indexed)
      AnimatorState(name: state, clip: clip, loop: false, x: 520, y: 400.0 + 160 * row),
    // A row a chain, its strikes in order.
    for (final (row, chain) in combos.chains.values.indexed)
      for (final (column, strike) in chain.indexed)
        AnimatorState(name: strike, loop: false, x: 780 + 220.0 * column, y: 160.0 * row),
  ],
  transitions: [
    // A jump pressed on the ground: its take-off, the crouch and spring, quickly.
    const AnimatorTransition(
      from: AnimatorTransition.anyState,
      to: 'Jump',
      conditions: [
        AnimatorCondition(parameter: 'jumping'),
        AnimatorCondition(parameter: 'grounded'),
      ],
      duration: 0.05,
    ),
    // Going up in a jump: off its take-off, or a jump taken just off an edge.
    const AnimatorTransition(
      from: AnimatorTransition.anyState,
      to: 'Rise',
      conditions: [
        AnimatorCondition(parameter: 'jumping'),
        AnimatorCondition(parameter: 'grounded', value: false),
        AnimatorCondition(parameter: 'verticalSpeed', op: AnimatorOp.greater, value: 0),
      ],
      duration: 0.1,
    ),
    // Over the top: coming down.
    const AnimatorTransition(
      from: 'Rise',
      to: 'Fall',
      conditions: [AnimatorCondition(parameter: 'verticalSpeed', op: AnimatorOp.lessOrEqual, value: 0)],
      duration: 0.2,
    ),
    // Off an edge, not jumping: falling.
    const AnimatorTransition(
      from: AnimatorTransition.anyState,
      to: 'Fall',
      conditions: [
        AnimatorCondition(parameter: 'grounded', value: false),
        AnimatorCondition(parameter: 'jumping', value: false),
      ],
      duration: 0.2,
    ),
    // Down, the jump over (on the ground its take-off is still winding up):
    // still, the landing; moving, straight on; crouch held, crouched. Before
    // going over the top, which a landing at the top of a hop also meets.
    for (final air in const ['Jump', 'Rise', 'Fall']) ...[
      AnimatorTransition(
        from: air,
        to: 'Land',
        conditions: const [
          AnimatorCondition(parameter: 'grounded'),
          AnimatorCondition(parameter: 'jumping', value: false),
          AnimatorCondition(parameter: 'crouching', value: false),
          AnimatorCondition(parameter: 'planarSpeed', op: AnimatorOp.less, value: _landStill),
        ],
        priority: 1,
        duration: 0.06,
      ),
      AnimatorTransition(
        from: air,
        to: 'Move',
        conditions: const [
          AnimatorCondition(parameter: 'grounded'),
          AnimatorCondition(parameter: 'jumping', value: false),
          AnimatorCondition(parameter: 'crouching', value: false),
          AnimatorCondition(parameter: 'planarSpeed', op: AnimatorOp.greaterOrEqual, value: _landStill),
        ],
        priority: 1,
        duration: 0.15,
      ),
      AnimatorTransition(
        from: air,
        to: 'Crouch',
        conditions: const [
          AnimatorCondition(parameter: 'grounded'),
          AnimatorCondition(parameter: 'jumping', value: false),
          AnimatorCondition(parameter: 'crouching'),
        ],
        priority: 1,
        duration: 0.15,
      ),
    ],
    // Landed: back on its feet once through, or as soon as it moves off or
    // crouches.
    const AnimatorTransition(from: 'Land', to: 'Move', hasExitTime: true, duration: 0.25),
    const AnimatorTransition(
      from: 'Land',
      to: 'Move',
      conditions: [AnimatorCondition(parameter: 'planarSpeed', op: AnimatorOp.greater, value: 0.3)],
      duration: 0.15,
    ),
    const AnimatorTransition(
      from: 'Land',
      to: 'Crouch',
      conditions: [AnimatorCondition(parameter: 'crouching')],
      duration: 0.2,
    ),
    const AnimatorTransition(
      from: 'Move',
      to: 'Crouch',
      conditions: [AnimatorCondition(parameter: 'crouching', value: true)],
      duration: 0.2,
    ),
    const AnimatorTransition(
      from: 'Crouch',
      to: 'Move',
      conditions: [AnimatorCondition(parameter: 'crouching', value: false)],
      duration: 0.2,
    ),
    // Stopped after a sprint: getting its breath back, until it has or moves.
    const AnimatorTransition(
      from: 'Move',
      to: 'Winded',
      conditions: [AnimatorCondition(parameter: 'winded', value: true)],
      duration: 0.4,
    ),
    const AnimatorTransition(
      from: 'Winded',
      to: 'Move',
      conditions: [AnimatorCondition(parameter: 'winded', value: false)],
      duration: 0.3,
    ),
    // Put back after a fall: once on its feet, it hangs its head (before
    // any landing), once through, or until it moves off.
    const AnimatorTransition(
      from: AnimatorTransition.anyState,
      to: 'Dejected',
      conditions: [
        AnimatorCondition(parameter: 'dejected'),
        AnimatorCondition(parameter: 'grounded', value: true),
      ],
      priority: 2,
      duration: 0.3,
    ),
    const AnimatorTransition(from: 'Dejected', to: 'Move', hasExitTime: true, duration: 0.4),
    const AnimatorTransition(
      from: 'Dejected',
      to: 'Move',
      conditions: [AnimatorCondition(parameter: 'planarSpeed', op: AnimatorOp.greater, value: 0.3)],
      duration: 0.2,
    ),
    // Each strike from wherever the player is (it strikes only on its feet);
    // strikes start and end in the guard, so between them the fade is short.
    for (final strike in combos.strikes.keys)
      AnimatorTransition(
        from: AnimatorTransition.anyState,
        to: strike,
        conditions: [AnimatorCondition(parameter: strike)],
        duration: 0.08,
      ),
    // A strike over with none to follow: the guard.
    for (final strike in combos.strikes.keys)
      AnimatorTransition(
        from: strike,
        to: 'Guard',
        conditions: const [AnimatorCondition(parameter: 'striking', value: false)],
        duration: 0.1,
      ),
    // A dodge or a flinch, from wherever the player is (on its feet: the game
    // starts them only there); a second blow flinches it again.
    for (final MapEntry(key: clip, value: (state, _)) in _defenseMoves.entries)
      AnimatorTransition(
        from: AnimatorTransition.anyState,
        to: state,
        conditions: [AnimatorCondition(parameter: clip)],
        priority: 1,
        duration: clip == 'hit' ? 0.06 : 0.08,
        canTransitionToSelf: clip == 'hit',
      ),
    // Over: its guard.
    for (final (state, held) in _defenseMoves.values)
      AnimatorTransition(
        from: state,
        to: 'Guard',
        conditions: [AnimatorCondition(parameter: held, value: false)],
        duration: 0.25,
      ),
    // Kept a while, the guard settles into a bounce on its toes.
    const AnimatorTransition(from: 'Guard', to: 'Bounce', hasExitTime: true, exitTime: _bounceAfter, duration: 0.3),
    for (final guard in const ['Guard', 'Bounce'])
      AnimatorTransition(
        from: guard,
        to: 'Move',
        conditions: const [AnimatorCondition(parameter: 'inCombat', value: false)],
        duration: 0.25,
      ),
  ],
);

void main() {
  test('writes the level and the play order', () {
    final context = EngineContext()
      ..install(Graphics3D())
      ..install(Physics3D())
      ..install(ThirdPersonKit.extension);
    _level();
    final scene = {
      'version': SceneFormat.current,
      'name': 'level_01',
      'mode': '3d',
      'entities': [
        for (final (name, components) in _entities)
          {
            'name': name,
            'parentName': null,
            'components': [for (final c in components) context.definitions.encode(c)!],
          },
      ],
    };
    const encoder = JsonEncoder.withIndent('  ');
    File('assets/scenes/level_01.scene.json').writeAsStringSync('${encoder.convert(scene)}\n');
    File('assets/scenes/scenes.json').writeAsStringSync('${encoder.convert({'scenes': ['level_01']})}\n');

    // What was written loads.
    final world = World(context: context)..initialize();
    addTearDown(world.dispose);
    final loaded = SceneLoader.load(world, jsonDecode(File('assets/scenes/level_01.scene.json').readAsStringSync()) as Map<String, dynamic>);
    expect(loaded, hasLength(_entities.length));
  });

  test("writes the player's animator graph", () {
    Directory('assets/animators').createSync(recursive: true);
    final combos = ComboSet.parse(File(_combosPath).readAsStringSync());
    expect(combos.validate(), isEmpty);
    File('assets/animators/player.animator.json').writeAsStringSync(_playerGraph(combos).encode());
    expect(AnimatorGraph.parse(File('assets/animators/player.animator.json').readAsStringSync()).validate(), isEmpty);
  });
}
