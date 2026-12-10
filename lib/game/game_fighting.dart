import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart'
    show
        PlayerRespawn3DEvent,
        Strike,
        ThirdPersonCombatComponent,
        ThirdPersonControllerComponent,
        ThirdPersonControllerSystem;

/// Taking blows and getting out of their way, for the player and the
/// enemies alike: the moves the player's model plays for them
/// ([FightMoves]), an enemy's blow coming home ([EnemyBlow3DEvent]) and
/// landing on the player ([PlayerHurt3DEvent]), and the player's side of it
/// ([PlayerDefense3DSystem], [PlayerDefenseMotion3DSystem]). The enemies'
/// side is in game_characters.dart, and what a player's blow does to them
/// in `KnockDown3DSystem`.

/// A move that takes a fighter over a while: a flinch or a dodge, played by
/// the clip [clip] (and its animator's trigger of that name).
final class FightMove {
  /// [clip], [seconds] long, holding the fighter [hold] seconds; it goes
  /// back [travel] metres on the way.
  const FightMove(this.clip, this.seconds, {required this.hold, this.travel = 0, this.travelStart = 0, this.travelEnd = 0});

  /// The clip that plays it, and the trigger that starts it.
  final String clip;

  /// The clip's length, seconds.
  final double seconds;

  /// How long it holds the fighter, seconds: no moving, jumping or striking
  /// till then. A little less than [seconds]: the clip's last moments,
  /// settling back, fade into whatever comes next.
  final double hold;

  /// How far it goes back, metres: the travel the build took out of the
  /// clip (player.hra.json, `travel`), for the game to move the fighter by.
  /// It goes on a smooth curve from [travelStart] to [travelEnd] seconds in.
  final double travel;

  /// When its travel starts and ends, seconds into the clip.
  final double travelStart, travelEnd;

  /// How far back it has gone [t] seconds in.
  double travelledAt(double t) {
    if (travel == 0) return 0;
    final u = ((t - travelStart) / (travelEnd - travelStart)).clamp(0.0, 1.0);
    return travel * u * u * (3 - 2 * u);
  }

  @override
  String toString() => 'FightMove($clip)';
}

/// The player model's moves for taking and dodging blows (assets/models/
/// player.glb; the lengths as the build made them).
abstract final class FightMoves {
  /// A blow taken: doubled over, and back up. Held a little under the
  /// time between an enemy's blows in a chain (about 0.6 s), so a player hit
  /// has a moment to dodge the next.
  static const flinch = FightMove('hit', 0.9667, hold: 0.55);

  /// A duck and weave on the spot.
  static const weave = FightMove('dodge', 1.5, hold: 1.2);

  /// A hop back and two steps after it, 2.34 m all told.
  static const hopBack = FightMove(
    'dodge_back',
    1.7667,
    hold: 1.45,
    travel: 2.3368,
    travelStart: 0.1833,
    travelEnd: 1.3333,
  );

  /// The two dodges.
  static const dodges = [weave, hopBack];

  /// A flinch's push away from the blow: this fast at first (m/s), slowing
  /// to a stop over [pushTime] seconds — 0.2 m, so an enemy staggered twice
  /// is still in reach of the player's third blow.
  static const double pushSpeed = 2.0, pushTime = 0.2;

  /// How far a flinch's push has gone [t] seconds in, metres.
  static double pushedAt(double t) {
    final s = t.clamp(0.0, pushTime);
    return pushSpeed * (s - s * s / (2 * pushTime));
  }
}

/// An enemy's blow coming home on [target]: within its reach, in front of
/// it. It lands unless [target] is dodging.
final class EnemyBlow3DEvent extends GameEvent {
  /// [enemy]'s [strike] coming home on [target].
  EnemyBlow3DEvent(this.enemy, this.target, this.strike);

  /// Who struck.
  final Entity enemy;

  /// Who it is aimed at: the player.
  final Entity target;

  /// The strike.
  final Strike strike;
}

/// An enemy's blow landed on [player]: it flinches.
final class PlayerHurt3DEvent extends GameEvent {
  /// [player] hit by [by].
  PlayerHurt3DEvent(this.player, this.by);

  /// Who was hit.
  final Entity player;

  /// The enemy that hit it.
  final Entity by;
}

/// [facing] turned toward [target] (radians about the vertical) by at most
/// [turn] radians a second over [dt].
double _turnTo(double facing, double target, double turn, double dt) {
  var delta = (target - facing + math.pi) % (2 * math.pi) - math.pi;
  final step = turn * dt;
  if (delta.abs() > step) delta = step * delta.sign;
  return facing + delta;
}

/// A dodge or flinch the player is in.
class _Defense {
  _Defense(this.move, this.facing);

  final FightMove move;

  /// Seconds into it, as this step starts.
  double time = 0;

  /// Started since the last step began (by a blow): its time starts at 0
  /// with the next step.
  bool fresh = true;

  /// Which way the player faces (0 along +Z), kept through a dodge.
  double facing;

  /// Which way a flinch turns it: toward who struck.
  double? toward;

  /// Which way a flinch pushes it, along the ground.
  final Vector3 push = Vector3.zero();

  bool get isFlinch => move == FightMoves.flinch;
}

/// The player's dodges and flinches. The `dodge` button ducks and weaves on
/// the spot ([FightMoves.weave]), or — with the stick pulled back, away from
/// where the player faces — hops back ([FightMoves.hopBack]). An enemy's blow
/// that comes home ([EnemyBlow3DEvent]) while the player is on its feet and
/// not dodging makes it flinch ([FightMoves.flinch]): pushed back a little,
/// turned to who hit it, its strike cut short. A dodge or a flinch holds the
/// player — no moving, jumping, crouching or striking until it is over — and
/// an enemy's blow misses it while it dodges; it ends in its guard.
///
/// Its animator plays them on the triggers `hit`, `dodge` and `dodge_back`,
/// and leaves them as the bools `flinching` and `dodging` (set here) go false.
/// Runs before the controller and the strikes, hiding the player's controls
/// from them while it holds it; [PlayerDefenseMotion3DSystem], after the
/// controller, moves it.
class PlayerDefense3DSystem extends System {
  /// The button that dodges.
  static const String dodgeAction = 'dodge';

  /// The stick pushed further than this, and away from where the player
  /// faces (more than 120° from it), hops back.
  static const double backStick = 0.5;

  @override
  int get priority => SystemPriorities.playerControl + 3;

  @override
  List<Type> get requiredComponents => const [
    TransformComponent,
    ThirdPersonControllerComponent,
    InputComponent,
    AnimatorComponent,
  ];

  final Map<Entity, _Defense> _defenses = {};
  final List<EventSubscription> _subscriptions = [];

  /// The dodge or flinch [player] is in; null for none.
  FightMove? moveOf(Entity player) => _defenses[player]?.move;

  /// Whether [player] is dodging: an enemy's blow misses it.
  bool isDodging(Entity player) => _defenses[player]?.isFlinch == false;

  /// Whether [player] is flinching from a blow.
  bool isFlinching(Entity player) => _defenses[player]?.isFlinch ?? false;

  @override
  void onAddedToWorld() {
    _subscriptions.addAll([
      world.events.on<EnemyBlow3DEvent>(_blow),
      // Put back after a fall: whatever it was doing is over.
      world.events.on<PlayerRespawn3DEvent>((e) {
        final defense = _defenses.remove(e.player);
        if (defense != null) _clear(e.player, defense);
      }),
    ]);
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
    for (final entity in entities) {
      if (!entity.isActive) continue;
      final control = entity.getComponent<ThirdPersonControllerComponent>()!;
      final input = entity.getComponent<InputComponent>()!;
      final combat = entity.getComponent<ThirdPersonCombatComponent>();
      var defense = _defenses[entity];
      if (defense != null) {
        if (defense.fresh) {
          defense.fresh = false;
        } else {
          defense.time += deltaTime;
        }
        // Held its while, or the ground gone from under it: over.
        if (defense.time >= defense.move.hold - 1e-9 || !_grounded(entity, control)) {
          _defenses.remove(entity);
          _clear(entity, defense);
          defense = null;
        }
      }
      if (defense == null &&
          input.wasPressed(dodgeAction) &&
          _grounded(entity, control) &&
          !control.isJumping &&
          !control.isCrouching &&
          !(combat?.isStriking ?? false)) {
        final move = _pulledBack(input.vector(control.moveAction), control) ? FightMoves.hopBack : FightMoves.weave;
        defense = _start(entity, move, control)..fresh = false;
      }
      if (defense != null) _hold(input, control, combat);
      entity.getComponent<AnimatorComponent>()!.parameters
        ..['dodging'] = defense != null && !defense.isFlinch
        ..['flinching'] = defense?.isFlinch ?? false;
    }
    _defenses.removeWhere((entity, _) => !entity.isAlive);
  }

  /// Whether [control]'s player stands on ground.
  static bool _grounded(Entity entity, ThirdPersonControllerComponent control) =>
      entity.getComponent<CharacterBody3DComponent>()?.isGrounded ?? control.isGrounded;

  /// Whether [stick] (y down: up is away from the camera) points away from
  /// where the player faces, far enough to hop back.
  bool _pulledBack(Offset stick, ThirdPersonControllerComponent control) {
    final length = stick.distance;
    if (length <= backStick) return false;
    // Along the ground, as the controller turns it by the camera's yaw.
    final yaw = world.getSystem<ThirdPersonControllerSystem>()?.cameraYaw() ?? 0;
    final x = math.cos(yaw) * stick.dx - math.sin(yaw) * stick.dy;
    final z = -math.sin(yaw) * stick.dx - math.cos(yaw) * stick.dy;
    return (x * math.sin(control.facing) + z * math.cos(control.facing)) / length < -0.5;
  }

  _Defense _start(Entity entity, FightMove move, ThirdPersonControllerComponent control) {
    final old = _defenses[entity];
    final animator = entity.getComponent<AnimatorComponent>()!;
    if (old != null) animator.resetTrigger(old.move.clip);
    final defense = _defenses[entity] = _Defense(move, control.facing);
    animator.setTrigger(move.clip);
    // Its strike (if any) cut short, and its guard up after.
    final combat = entity.getComponent<ThirdPersonCombatComponent>();
    if (combat != null) {
      final strike = combat.strike?.name;
      if (strike != null) animator.resetTrigger(strike);
      combat
        ..strike = null
        ..queued = null
        ..guardLeft = combat.guardTime;
    }
    return defense;
  }

  /// A dodge or flinch over: its trigger, if no transition took it, is not
  /// left to fire later.
  void _clear(Entity entity, _Defense defense) {
    final animator = entity.getComponent<AnimatorComponent>();
    animator?.resetTrigger(defense.move.clip);
    animator?.parameters
      ?..['dodging'] = false
      ..['flinching'] = false;
  }

  /// The controls hidden from the controller and the strikes this step.
  static void _hold(InputComponent input, ThirdPersonControllerComponent control, ThirdPersonCombatComponent? combat) {
    input.vectors[control.moveAction] = Offset.zero;
    for (final action in [
      control.jumpAction,
      control.crouchAction,
      control.sprintAction,
      dodgeAction,
      if (combat != null) ...[combat.punchAction, combat.kickAction],
    ]) {
      input.pressed.remove(action);
      input.performed.remove(action);
      input.down[action] = false;
      input.axes[action] = 0;
    }
  }

  void _blow(EnemyBlow3DEvent e) {
    final player = e.target;
    final control = player.getComponent<ThirdPersonControllerComponent>();
    if (control == null || player.getComponent<AnimatorComponent>() == null || !player.isActive) return;
    // Dodging, or off the ground (in a jump, its wind-up too): it misses.
    if (isDodging(player) || !_grounded(player, control) || control.isJumping) return;
    final at = player.getComponent<TransformComponent>()!.position;
    final from = e.enemy.getComponent<TransformComponent>()?.position ?? at;
    final defense = _start(player, FightMoves.flinch, control);
    final away = defense.push..setValues(at.x - from.x, 0, at.z - from.z);
    if (away.lengthSquared > 1e-9) {
      away.normalize();
      defense.toward = math.atan2(-away.x, -away.z);
    } else {
      away.setValues(-math.sin(control.facing), 0, -math.cos(control.facing));
    }
    _hold(player.getComponent<InputComponent>()!, control, player.getComponent<ThirdPersonCombatComponent>());
    player.getComponent<AnimatorComponent>()!.parameters
      ..['dodging'] = false
      ..['flinching'] = true;
    world.events.fire(PlayerHurt3DEvent(player, e.enemy));
  }
}

/// Moves the player through its dodges and flinches ([PlayerDefense3DSystem]):
/// after the controller (which the held controls leave standing still) and
/// before physics, it keeps the way it faces — a flinch turns it to who hit
/// it — and gives its body the hop back's travel or the flinch's push.
class PlayerDefenseMotion3DSystem extends System {
  /// How fast a flinch turns the player to who hit it, radians a second.
  static const double flinchTurn = 18;

  @override
  int get priority => SystemPriorities.playerControl - 1;

  @override
  List<Type> get requiredComponents => const [
    TransformComponent,
    ThirdPersonControllerComponent,
    CharacterBody3DComponent,
  ];

  final Quaternion _turn = Quaternion.identity();

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    final defenses = world.getSystem<PlayerDefense3DSystem>()?._defenses;
    if (defenses == null || defenses.isEmpty) return;
    for (final entity in entities) {
      final defense = defenses[entity];
      if (defense == null) continue;
      final control = entity.getComponent<ThirdPersonControllerComponent>()!;
      final body = entity.getComponent<CharacterBody3DComponent>()!;
      final move = defense.move;
      final toward = defense.toward;
      if (toward != null) defense.facing = _turnTo(defense.facing, toward, flinchTurn, deltaTime);
      control
        ..facing = defense.facing
        ..planarVelocity.setZero();
      _turn.setAxisAngle(0, 1, 0, defense.facing + control.facingOffset);
      entity.getComponent<TransformComponent>()!.setRotation(_turn);

      // This step's share of the hop's travel (back from where it faces as
      // it started) or of the flinch's push, as a velocity.
      final t0 = defense.time, t1 = t0 + deltaTime;
      var dx = 0.0, dz = 0.0;
      if (move.travel > 0) {
        final d = move.travelledAt(t1) - move.travelledAt(t0);
        dx = -math.sin(defense.facing) * d;
        dz = -math.cos(defense.facing) * d;
      } else if (defense.isFlinch) {
        final d = FightMoves.pushedAt(t1) - FightMoves.pushedAt(t0);
        dx = defense.push.x * d;
        dz = defense.push.z * d;
      }
      body.moveVelocity.setValues(dx / deltaTime, 0, dz / deltaTime);
    }
  }
}
