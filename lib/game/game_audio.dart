import 'dart:math' as math;

import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';

/// The game's sound files (made by `dart run tool/make_sounds.dart`).
abstract final class GameSounds {
  static const footsteps = [
    'assets/audio/footstep_1.wav',
    'assets/audio/footstep_2.wav',
    'assets/audio/footstep_3.wav',
    'assets/audio/footstep_4.wav',
  ];
  static const jump = 'assets/audio/jump.wav';
  static const land = 'assets/audio/land.wav';
  static const coin = 'assets/audio/coin.wav';
  static const checkpoint = 'assets/audio/checkpoint.wav';
  static const respawn = 'assets/audio/respawn.wav';
  static const impact = 'assets/audio/impact.wav';

  /// Every one-shot, loaded before the first is needed.
  static const all = [...footsteps, jump, land, coin, checkpoint, respawn, impact];
}

/// The sounds the play makes, in 3-D where they happen: the player's steps as
/// its feet land, its jumps and landings, coins taken, a checkpoint reached,
/// a respawn, and things knocking into each other.
///
/// The looping sounds of the level — the orb's hum, the lift's motor, the
/// coins' sparkle, the wind, the music — are its own: `AudioSourceComponent`
/// and `AudioStreamComponent` in the scene, and the listener an
/// `AudioListenerComponent` on the player, facing like the camera.
class GameAudioSystem extends System {
  /// Plays through [audio].
  GameAudioSystem(this.audio, {math.Random? random}) : _random = random ?? math.Random();

  /// Where the sounds go.
  final AudioEngine audio;

  final math.Random _random;

  @override
  int get priority => SystemPriorities.gameplay;

  @override
  List<Type> get requiredComponents => [TransformComponent, ThirdPersonControllerComponent];

  final List<EventSubscription> _subscriptions = [];

  /// How far each walker with no walk cycle to follow is through its step,
  /// 0–1.
  final Map<Entity, double> _stride = {};

  /// The walk cycle each walker's steps follow: the blend its animation
  /// plays, and how far it had gone — loops and phase — when last looked at.
  final Map<Entity, ({List<String> clips, double at})> _cycle = {};
  int _lastStep = -1;

  /// Each body's velocity at the end of the last step: how fast it came in,
  /// for how hard it hits — by the time the hit is told, it has bounced.
  final Map<Entity, Vector3> _incoming = {};

  /// When each body last made a knock, so a crate settling does not rattle.
  final Map<Entity, double> _lastKnock = {};
  double _clock = 0;

  /// How far a step of the player's walk, run and crouched walk goes, metres:
  /// half a cycle of its clip, the same however fast the clip plays (its
  /// feet's speed times its length, over two). The player walks crouched with
  /// its walk.
  static const double walkStep = 1.82 * 31 / 30 / 2;
  static const double runStep = 5.96 * 19 / 30 / 2;
  static const double crouchStep = walkStep;

  /// The player walks up to this speed (m/s) and runs from [runFrom], the two
  /// blended between, as its animator graph plays them.
  static const double walkUpTo = 2.0;
  static const double runFrom = 4.5;

  /// Slower than this (m/s) along the ground is standing still: no steps.
  /// Below the crouched walk's own pace, 0.415 m/s.
  static const double stepSpeed = 0.3;

  /// A fall slower than this (m/s) lands without a sound.
  static const double landSpeed = 3;

  /// Bodies meeting slower than this (m/s) make no knock.
  static const double knockSpeed = 1;

  @override
  void onAddedToWorld() {
    final events = world.events;
    _subscriptions.addAll([
      events.on<Jumped3DEvent>((e) => _at(e.player, GameSounds.jump, volume: 0.8)),
      events.on<Landed3DEvent>((e) {
        if (e.fallSpeed < landSpeed) return;
        _at(e.player, GameSounds.land, volume: (e.fallSpeed / 12).clamp(0.35, 1.0));
        _stride[e.player] = 0;
      }),
      events.on<PickupCollected3DEvent>((e) => _at(e.pickup, GameSounds.coin, pitch: _vary(0.04))),
      events.on<CheckpointActivated3DEvent>((e) => _at(e.checkpoint, GameSounds.checkpoint)),
      // Back at the spawn: heard as itself, not from where it fell.
      events.on<PlayerRespawn3DEvent>((_) => audio.playSfx(GameSounds.respawn, volume: 0.8)),
      events.on<CollisionEnter3DEvent>(_knock),
    ]);
    audio.preload(GameSounds.all);
  }

  @override
  void onRemovedFromWorld() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    _clock += deltaTime;
    for (final entity in entities) {
      final control = entity.getComponent<ThirdPersonControllerComponent>()!;
      final speed = control.planarSpeed;
      final walking = control.isGrounded && speed >= stepSpeed;
      // Animated, a step is a foot put down; else a step's length gone.
      final player = entity.getComponent<AnimationPlayerComponent>();
      final stepped = player != null && player.duration > 0
          ? _footDown(entity, player) && walking
          : _strode(entity, control, deltaTime, walking);
      if (!stepped) continue;
      _at(entity, _nextStep(), volume: (0.45 + speed * 0.04).clamp(0.0, 0.8), pitch: _vary(0.08));
    }
    // How fast each body goes, for the knocks of the next step.
    for (final body in world.query([RigidBody3DComponent])) {
      final rigid = body.getComponent<RigidBody3DComponent>()!;
      (_incoming[body] ??= Vector3.zero()).setFrom(rigid.linearVelocity);
    }
    _incoming.removeWhere((entity, _) => !entity.isAlive);
    _lastKnock.removeWhere((entity, _) => !entity.isAlive);
    _cycle.removeWhere((entity, _) => !entity.isAlive);
    _stride.removeWhere((entity, _) => !entity.isAlive);
  }

  /// How far a step of the player's goes at [speed] m/s: its walk's up to
  /// [walkUpTo], its run's from [runFrom], and its crouched walk's while
  /// [crouching]. Between, the blend's cycle is its walk's and its run's
  /// cycles mixed by weight (the animator's rule), and a step is half of
  /// what that cycle covers.
  static double stepLength(double speed, {bool crouching = false}) {
    if (crouching) return crouchStep;
    if (speed <= walkUpTo) return walkStep;
    if (speed >= runFrom) return runStep;
    final run = (speed - walkUpTo) / (runFrom - walkUpTo);
    final walkCycle = 2 * walkStep / walkUpTo, runCycle = 2 * runStep / runFrom;
    return speed * (walkCycle + (runCycle - walkCycle) * run) / 2;
  }

  /// Whether [player]'s walk cycle put a foot down since it was last looked
  /// at. A looping blend — the player's walk, run or crouched walk — is a
  /// cycle of two steps: the left heel lands as it starts, the right half
  /// way through. Anything else it plays (a jump, the guard, a strike) puts
  /// none down.
  bool _footDown(Entity entity, AnimationPlayerComponent player) {
    if (!player.isBlending || !player.playingLoop) {
      _cycle.remove(entity);
      return false;
    }
    final at = player.cycles + player.phase;
    final last = _cycle[entity];
    _cycle[entity] = (clips: player.blendClips, at: at);
    // A blend just begun counts from where it starts.
    if (last == null || !identical(last.clips, player.blendClips)) return false;
    return (at * 2).floor() > (last.at * 2).floor();
  }

  /// Whether a walker with no walk cycle to follow has gone a step's length
  /// ([stepLength]) since its last.
  bool _strode(Entity entity, ThirdPersonControllerComponent control, double deltaTime, bool walking) {
    if (!walking) {
      // The first step comes soon after it sets off.
      _stride[entity] = 0.7;
      return false;
    }
    final speed = control.planarSpeed;
    final gone = (_stride[entity] ?? 0.7) + speed * deltaTime / stepLength(speed, crouching: control.isCrouching);
    _stride[entity] = gone % 1;
    return gone >= 1;
  }

  /// Two bodies met: a knock at the contact, as loud as they hit, a little
  /// higher for a light body.
  void _knock(CollisionEnter3DEvent e) {
    final a = _incoming[e.entityA] ?? Vector3.zero();
    final b = _incoming[e.entityB] ?? Vector3.zero();
    final closing = (a - b).dot(e.normal).abs();
    if (closing < knockSpeed) return;
    for (final entity in [e.entityA, e.entityB]) {
      if (_clock - (_lastKnock[entity] ?? -1) < 0.12) return;
    }
    _lastKnock[e.entityA] = _lastKnock[e.entityB] = _clock;
    final mass = [e.entityA, e.entityB]
        .map((x) => x.getComponent<RigidBody3DComponent>())
        .where((r) => r != null && r.bodyType == Body3DType.dynamic)
        .map((r) => r!.mass)
        .fold(0.0, math.max);
    audio.playSfx(
      GameSounds.impact,
      volume: ((closing - knockSpeed) / 6).clamp(0.15, 1.0),
      pitch: (1.35 - mass / 40).clamp(0.75, 1.3) * _vary(0.05),
      position3D: Audio3DPosition(e.point.x, e.point.y, e.point.z),
      settings3D: _near,
    );
  }

  /// How the play's sounds carry: full within 2 m, gone past 30, muffled
  /// towards the far end.
  static const Audio3DSettings _near = Audio3DSettings(minDistance: 2, maxDistance: 30, farCutoff: 2500);

  void _at(Entity entity, String sound, {double volume = 1, double pitch = 1}) {
    final p = entity.getComponent<TransformComponent>()?.position;
    audio.playSfx(
      sound,
      volume: volume,
      pitch: pitch,
      position3D: p == null ? null : Audio3DPosition(p.x, p.y, p.z),
      settings3D: _near,
    );
  }

  /// A footstep, never the same one twice in a row.
  String _nextStep() {
    final count = GameSounds.footsteps.length;
    var i = _random.nextInt(_lastStep < 0 ? count : count - 1);
    if (_lastStep >= 0 && i >= _lastStep) i++;
    _lastStep = i;
    return GameSounds.footsteps[i];
  }

  /// A pitch around 1, by up to [amount] either way.
  double _vary(double amount) => 1 + (_random.nextDouble() * 2 - 1) * amount;
}
