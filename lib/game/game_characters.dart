import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart' show ComboSet, Strike, ThirdPersonCombatComponent;

import 'game_components.dart' show KnockDown3DComponent, Staggered3DEvent;
import 'game_fighting.dart';

/// The level's other characters, made from the player's own model in their
/// own colours (assets/prefabs/npc.prefab.json and enemy.prefab.json): NPCs
/// that wander near where they stand and wave at the player, and enemies
/// that run at it and fight with its strikes, dodge some of the player's,
/// and flinch from its blows. They move over the ground themselves, with no
/// body of their own — a blow staggers an enemy, and the third in quick
/// succession, or a chain's last, knocks it down as a ragdoll
/// (`KnockDown3DComponent`).
///
/// Their systems step them as physics steps a body: each step starts by
/// keeping where they were as their previous pose
/// ([TransformComponent.capturePrevious]). A ragdoll starts moving as its
/// entity was (from the previous pose to this one), and the renderer draws
/// between the two; one left at where it was placed would fling a ragdoll at
/// hundreds of metres a second.

/// The rotation turning the model to face [yaw] (radians about the vertical,
/// 0 along +Z): its front is -Z unturned, as the player's controller has it
/// (`facingOffset` π).
Quaternion _facingRotation(double yaw) => Quaternion.axisAngle(Vector3(0, 1, 0), yaw + math.pi);

/// Which way [transform] has the model facing (the yaw [_facingRotation]
/// takes): how it was placed, before it first moves.
double _facingOf(TransformComponent transform) {
  final q = Quaternion.identity();
  transform.rotationInto(q);
  final front = Vector3(0, 0, -1);
  q.rotate(front);
  return math.atan2(front.x, front.z);
}

/// [facing] turned toward the direction ([dx], [dz]) by at most [turn]
/// radians a second over [dt].
double _turnToward(double facing, double dx, double dz, double turn, double dt) {
  final target = math.atan2(dx, dz);
  var delta = (target - facing + math.pi) % (2 * math.pi) - math.pi;
  final step = turn * dt;
  if (delta.abs() > step) delta = step * delta.sign;
  return facing + delta;
}

/// The player, found by name.
Entity? _player(World world) => world.findEntityByName('Player');

// ── NPCs ─────────────────────────────────────────────────────────────────────

/// A bystander: walks unhurried between points of its own within
/// [wanderRadius] of where it starts, stopping a while at each; when the
/// player comes within [greetDistance] it stops, turns to it and waves
/// (its animator's `greet`). Its animator reads `planarSpeed`, how fast it
/// walks; [Npc3DSystem] moves it.
class Npc3DComponent extends Component {
  /// Wanders within [wanderRadius] metres at [walkSpeed] m/s, waiting about
  /// [pause] seconds at each point.
  Npc3DComponent({this.wanderRadius = 3, this.walkSpeed = 1.2, this.pause = 3, this.greetDistance = 4});

  /// How far from where it starts it wanders, metres.
  double wanderRadius;

  /// How fast it walks, m/s.
  double walkSpeed;

  /// About how long it stands at each point, seconds.
  double pause;

  /// How near the player comes before it stops and waves, metres.
  double greetDistance;

  // Runtime.
  Vector3? _home;
  Vector3? _target;
  double _wait = 0;
  double _facing = 0;
  math.Random? _random;

  /// Where it is walking to now (runtime); null while it stands.
  Vector3? get target => _target;
}

/// Moves [Npc3DComponent]s: wandering, and waving at the player near them.
class Npc3DSystem extends System {
  @override
  List<Type> get requiredComponents => const [TransformComponent, Npc3DComponent, AnimatorComponent];

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    final at = _player(world)?.getComponent<TransformComponent>()?.position;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final npc = entity.getComponent<Npc3DComponent>()!;
      final transform = entity.getComponent<TransformComponent>()!..capturePrevious();
      final position = transform.position;
      if (npc._home == null) npc._facing = _facingOf(transform);
      final home = npc._home ??= Vector3.copy(position);
      final random = npc._random ??= math.Random(entity.name.hashCode);
      var speed = 0.0, greet = 0.0;
      final dx = at == null ? 0.0 : at.x - position.x, dz = at == null ? 0.0 : at.z - position.z;
      if (at != null && dx * dx + dz * dz < npc.greetDistance * npc.greetDistance) {
        // The player near: stop, turn to it and wave.
        greet = 1;
        npc._facing = _turnToward(npc._facing, dx, dz, 6, deltaTime);
      } else if (npc._wait > 0) {
        npc._wait -= deltaTime;
      } else {
        final target = npc._target ??= () {
          final angle = random.nextDouble() * 2 * math.pi;
          final distance = npc.wanderRadius * math.sqrt(random.nextDouble());
          return Vector3(home.x + distance * math.sin(angle), home.y, home.z + distance * math.cos(angle));
        }();
        final tx = target.x - position.x, tz = target.z - position.z;
        final left = math.sqrt(tx * tx + tz * tz);
        if (left < 0.1) {
          npc._target = null;
          npc._wait = npc.pause * (0.6 + 0.8 * random.nextDouble());
        } else {
          speed = npc.walkSpeed;
          final step = math.min(left, speed * deltaTime);
          transform.translate(Vector3(tx / left * step, 0, tz / left * step));
          npc._facing = _turnToward(npc._facing, tx, tz, 4, deltaTime);
        }
      }
      transform.setRotation(_facingRotation(npc._facing));
      entity.getComponent<AnimatorComponent>()!.parameters
        ..['planarSpeed'] = speed
        ..['greet'] = greet;
    }
  }
}

// ── Enemies ──────────────────────────────────────────────────────────────────

/// A fighter: waits in its guard where it starts; when the player comes
/// within [sightRange] it runs at it, and within [reach] throws a chain of
/// the strikes in [combosPath] (two to five of one chain, the punches or
/// the kicks), rests a moment in its guard, and goes again. Each blow that
/// comes home on the player — within [reach] and half a metre more, in
/// front of it — makes it flinch, unless it dodges ([EnemyBlow3DEvent]). It
/// goes back to where it started when the player gets more than [leash]
/// metres from there.
///
/// A strike the player starts near it, it dodges [dodgeChance] of the time:
/// a duck and weave or a hop back ([FightMoves]), blows missing it
/// meanwhile. A `KnockDown3DComponent` beside it has the player's blows
/// stagger it — it flinches, pushed back, its strike cut short — or knock
/// it down; it stops while it lies. Its animator reads `planarSpeed`,
/// `striking`, `dodging` and `flinching`, a trigger per strike, and `hit`,
/// `dodge` and `dodge_back`; [Enemy3DSystem] moves it.
class Enemy3DComponent extends Component {
  /// Strikes from [combosPath]; sees the player within [sightRange] metres.
  Enemy3DComponent({
    this.combosPath = 'assets/models/player.combos.json',
    this.sightRange = 7,
    this.reach = 1.3,
    this.leash = 14,
    this.runSpeed = 4,
    this.walkSpeed = 2,
    this.rest = 1,
    this.dodgeChance = 0.3,
  });

  /// Asset path of its strikes and their chains.
  String combosPath;

  /// How near the player comes before it runs at it, metres.
  double sightRange;

  /// How near it gets before it strikes, metres.
  double reach;

  /// How far from where it started the player may lead it, metres.
  double leash;

  /// How fast it runs at the player, m/s.
  double runSpeed;

  /// How fast it walks back to where it started, m/s.
  double walkSpeed;

  /// About how long it keeps its guard between chains, seconds.
  double rest;

  /// How likely it dodges a strike the player starts near it, 0 to 1.
  double dodgeChance;

  // Runtime.
  Vector3? _home;
  double _facing = 0;
  Strike? _strike;
  double _strikeTime = 0;
  int _left = 0;
  double _restLeft = 0;
  bool _chasing = false;
  math.Random? _random;
  FightMove? _move;
  double _moveTime = 0;
  final Vector3 _away = Vector3.zero();

  /// The strike it is throwing (runtime); null when it throws none.
  Strike? get strike => _strike;

  /// The dodge or flinch it is in (runtime); null for none.
  FightMove? get move => _move;

  /// Whether it is dodging (runtime): blows miss it.
  bool get isDodging => _move != null && _move != FightMoves.flinch;

  /// Whether it is flinching from a blow (runtime).
  bool get isFlinching => _move == FightMoves.flinch;

  /// Whether it is running at the player (runtime).
  bool get isChasing => _chasing;
}

/// Moves [Enemy3DComponent]s: waiting, chasing the player, striking (its
/// blows that come home told, [EnemyBlow3DEvent]), dodging the player's
/// strikes, flinching from its blows (`Staggered3DEvent`), going home; and
/// nothing while a blow has them down.
class Enemy3DSystem extends System {
  /// Reads combo sets with [loader] (the asset bundle by default).
  Enemy3DSystem({Future<String> Function(String path)? loader}) : _loader = loader ?? rootBundle.loadString;

  final Future<String> Function(String path) _loader;
  final Map<String, ComboSet> _sets = {};
  final Set<String> _loading = {};
  EventSubscription? _staggers;

  // The player's strike at the last step, and where in its chain: a new
  // one is a strike it has just started.
  Strike? _playerStrike;
  int _playerStep = 0;

  /// An enemy's blow comes home on the player this far beyond its [Enemy3DComponent.reach],
  /// metres.
  static const double blowSlack = 0.5;

  @override
  List<Type> get requiredComponents => const [TransformComponent, Enemy3DComponent, AnimatorComponent];

  /// The combo set at [path], once it has loaded.
  ComboSet? combosAt(String path) {
    final known = _sets[path];
    if (known != null || !_loading.add(path)) return known;
    _loader(path).then((text) => _sets[path] = ComboSet.parse(text)).catchError((Object _) => ComboSet());
    return null;
  }

  @override
  void onAddedToWorld() {
    _staggers = world.events.on<Staggered3DEvent>(_staggered);
  }

  @override
  void onRemovedFromWorld() {
    _staggers?.cancel();
    _staggers = null;
  }

  /// A blow landed on an enemy without knocking it down: it flinches, its
  /// strike cut short, pushed away from who struck.
  void _staggered(Staggered3DEvent e) {
    final enemy = e.entity.getComponent<Enemy3DComponent>();
    final animator = e.entity.getComponent<AnimatorComponent>();
    if (enemy == null || animator == null) return;
    final at = e.entity.getComponent<TransformComponent>()!.position;
    final from = e.striker.getComponent<TransformComponent>()?.position ?? at;
    enemy._away.setValues(at.x - from.x, 0, at.z - from.z);
    if (enemy._away.lengthSquared > 1e-9) {
      enemy._away.normalize();
    } else {
      enemy._away.setValues(-math.sin(enemy._facing), 0, -math.cos(enemy._facing));
    }
    _begin(enemy, animator, FightMoves.flinch);
  }

  /// [enemy] starts [move]: its strike (if any) cut short.
  void _begin(Enemy3DComponent enemy, AnimatorComponent animator, FightMove move) {
    final strike = enemy._strike;
    if (strike != null) animator.resetTrigger(strike.name);
    final old = enemy._move;
    if (old != null) animator.resetTrigger(old.clip);
    enemy
      .._strike = null
      .._move = move
      .._moveTime = 0;
    animator
      ..setTrigger(move.clip)
      ..parameters['striking'] = false
      ..parameters['dodging'] = move != FightMoves.flinch
      ..parameters['flinching'] = move == FightMoves.flinch;
  }

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    final player = _player(world);
    final at = player?.getComponent<TransformComponent>()?.position;
    // A strike the player has just started (one its enemies near may dodge).
    final combat = player?.getComponent<ThirdPersonCombatComponent>();
    final playerStrike = combat?.strike, playerStep = combat?.step ?? 0;
    final struck = playerStrike != null && (playerStrike != _playerStrike || playerStep != _playerStep);
    _playerStrike = playerStrike;
    _playerStep = playerStep;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final enemy = entity.getComponent<Enemy3DComponent>()!;
      final transform = entity.getComponent<TransformComponent>()!..capturePrevious();
      final animator = entity.getComponent<AnimatorComponent>()!;
      final combos = combosAt(enemy.combosPath);
      final random = enemy._random ??= math.Random(entity.name.hashCode);
      final knock = entity.getComponent<KnockDown3DComponent>();
      void stand() => animator.parameters
        ..['planarSpeed'] = 0.0
        ..['striking'] = false
        ..['dodging'] = enemy.isDodging
        ..['flinching'] = enemy.isFlinching;

      // Down after a blow: it lies still, and takes a moment once it is up.
      if (entity.getComponent<Ragdoll3DComponent>()?.isLimp ?? false) {
        final strike = enemy._strike;
        if (strike != null) animator.resetTrigger(strike.name);
        final move = enemy._move;
        if (move != null) animator.resetTrigger(move.clip);
        enemy
          .._strike = null
          .._move = null
          .._chasing = false
          .._restLeft = enemy.rest + 0.5;
        knock?.evading = false;
        stand();
        continue;
      }

      final position = transform.position;
      if (enemy._home == null) enemy._facing = _facingOf(transform);
      final home = enemy._home ??= Vector3.copy(position);
      final dx = at == null ? 0.0 : at.x - position.x, dz = at == null ? 0.0 : at.z - position.z;
      final near = at == null ? double.infinity : math.sqrt(dx * dx + dz * dz);

      // A strike the player has just started near it, maybe dodged; not
      // while it strikes itself, dodges or flinches.
      if (struck &&
          combos != null &&
          enemy._strike == null &&
          enemy._move == null &&
          near <= (knock?.reach ?? enemy.reach) + blowSlack &&
          random.nextDouble() < enemy.dodgeChance) {
        _begin(enemy, animator, FightMoves.dodges[random.nextInt(FightMoves.dodges.length)]);
        // Facing the player as it goes.
        if (near > 1e-6) enemy._facing = math.atan2(dx, dz);
      }

      // Dodging or flinching: it plays out where it stands — a hop goes back
      // from where it faces, a flinch is pushed away from the blow, turning
      // to the player — then a moment in its guard.
      final move = enemy._move;
      if (move != null) {
        final t0 = enemy._moveTime, t1 = t0 + deltaTime;
        enemy._moveTime = t1;
        if (move.travel > 0) {
          final d = move.travelledAt(t1) - move.travelledAt(t0);
          transform.translate(Vector3(-math.sin(enemy._facing) * d, 0, -math.cos(enemy._facing) * d));
        } else if (move == FightMoves.flinch) {
          final d = FightMoves.pushedAt(t1) - FightMoves.pushedAt(t0);
          transform.translate(Vector3(enemy._away.x * d, 0, enemy._away.z * d));
          if (near < enemy.sightRange) enemy._facing = _turnToward(enemy._facing, dx, dz, 12, deltaTime);
        }
        if (t1 >= move.hold - 1e-9) {
          animator.resetTrigger(move.clip);
          enemy
            .._move = null
            .._restLeft = enemy.rest * 0.4;
        }
        knock?.evading = enemy.isDodging;
        transform.setRotation(_facingRotation(enemy._facing));
        stand();
        continue;
      }
      knock?.evading = false;
      if (combos == null) continue;
      final hx = at == null ? 0.0 : at.x - home.x, hz = at == null ? 0.0 : at.z - home.z;
      final inBounds = at != null && hx * hx + hz * hz < enemy.leash * enemy.leash;
      var speed = 0.0;

      void start(Strike strike) {
        enemy
          .._strike = strike
          .._strikeTime = 0
          .._left -= 1;
        animator.setTrigger(strike.name);
      }

      final strike = enemy._strike;
      if (strike != null) {
        // Striking: played out, then the next of the chain while the player
        // is still in reach, else its guard. Its blow comes home on the
        // player in reach and in front of it.
        final before = enemy._strikeTime;
        enemy._strikeTime += deltaTime;
        if (near < double.infinity) enemy._facing = _turnToward(enemy._facing, dx, dz, 3, deltaTime);
        if (player != null &&
            before < strike.hit - 1e-9 &&
            enemy._strikeTime >= strike.hit - 1e-9 &&
            near <= enemy.reach + blowSlack &&
            (near < 1e-6 || (dx * math.sin(enemy._facing) + dz * math.cos(enemy._facing)) / near > 0.5)) {
          world.events.fire(EnemyBlow3DEvent(entity, player, strike));
        }
        if (enemy._strikeTime >= strike.duration - 1e-9) {
          final next = combos.strikes[strike.next];
          if (next != null && enemy._left > 0 && near < enemy.reach + 0.7) {
            start(next);
          } else {
            enemy
              .._strike = null
              .._restLeft = enemy.rest * (0.7 + 0.6 * random.nextDouble());
          }
        }
      } else if (enemy._restLeft > 0) {
        // Keeping its guard a moment, facing the player near it.
        enemy._restLeft -= deltaTime;
        if (near < enemy.sightRange) enemy._facing = _turnToward(enemy._facing, dx, dz, 6, deltaTime);
      } else if (inBounds && near <= enemy.reach) {
        // In reach: a chain of two to five strikes, punches or kicks.
        final chains = combos.chains.values.where((c) => c.isNotEmpty).toList();
        if (chains.isNotEmpty) {
          final chain = chains[random.nextInt(chains.length)];
          enemy._left = math.min(chain.length, 2 + random.nextInt(4));
          final first = combos.strikes[chain.first];
          if (first != null) start(first);
        }
        enemy._facing = _turnToward(enemy._facing, dx, dz, 8, deltaTime);
      } else if (inBounds && (near < enemy.sightRange || (enemy._chasing && near < enemy.sightRange + 3))) {
        // Seen: run at it, up to its reach.
        enemy._chasing = true;
        speed = enemy.runSpeed;
        final step = math.min(near - enemy.reach * 0.9, speed * deltaTime);
        if (step > 0) transform.translate(Vector3(dx / near * step, 0, dz / near * step));
        enemy._facing = _turnToward(enemy._facing, dx, dz, 10, deltaTime);
      } else {
        // Nothing to fight: back to where it started, then its guard.
        enemy._chasing = false;
        final tx = home.x - position.x, tz = home.z - position.z;
        final away = math.sqrt(tx * tx + tz * tz);
        if (away > 0.2) {
          speed = enemy.walkSpeed;
          final step = math.min(away, speed * deltaTime);
          transform.translate(Vector3(tx / away * step, 0, tz / away * step));
          enemy._facing = _turnToward(enemy._facing, tx, tz, 6, deltaTime);
        }
      }
      transform.setRotation(_facingRotation(enemy._facing));
      animator.parameters
        ..['planarSpeed'] = speed
        ..['striking'] = enemy._strike != null
        ..['dodging'] = false
        ..['flinching'] = false;
    }
  }
}
