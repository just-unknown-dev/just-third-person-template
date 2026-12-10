import 'dart:math' as math;
import 'dart:ui' show Color, lerpDouble;

import 'package:flutter/material.dart' show Icons;
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart'
    show PlayerRespawn3DEvent, StrikeHit3DEvent, ThirdPersonCombatComponent, ThirdPersonControllerComponent;

import 'game_characters.dart';
import 'game_fighting.dart';

export 'game_characters.dart';
export 'game_fighting.dart';

/// The game's own components — a day and night that turn over the sky
/// ([DayNightCycle3DComponent]), things that turn on the spot ([Spin3DComponent]),
/// the level's NPCs and enemies ([Npc3DComponent], [Enemy3DComponent]), and
/// the player's dodges and flinches ([PlayerDefense3DSystem]) — and what runs
/// them. [extension] teaches them to the engine (saved, loaded,
/// shown in the editor); [systems] runs them.
abstract final class GameComponents {
  /// Give it to the engine (ThirdPersonGame.extensions).
  static const ContextExtension extension = _GameComponentsExtension();

  /// How they are saved, loaded and shown.
  static List<ComponentDefinition> get definitions => [dayNight, spin, knockDown, npc, enemy];

  /// Renamed in scene format 11, when every component's name came to end in
  /// `Component`: old name → new. Levels saved before load as they were.
  static const Map<String, String> renamedTypes = {
    'DayNightCycle3D': 'DayNightCycle3DComponent',
    'Spin3D': 'Spin3DComponent',
  };

  /// What runs them (ThirdPersonGame.systems), the player's moods, and its
  /// dodges and flinches.
  static List<System> systems() => [
    DayNightCycle3DSystem(),
    Spin3DSystem(),
    KnockDown3DSystem(),
    PlayerMood3DSystem(),
    PlayerDefense3DSystem(),
    PlayerDefenseMotion3DSystem(),
    Npc3DSystem(),
    Enemy3DSystem(),
  ];

  /// Animator parameters the game adds for the player's graph:
  /// `verticalSpeed`, how fast its body goes up (m/s; below 0 coming down),
  /// for its jump's rise and fall.
  static void registerAnimatorBindings(AnimatorBindings bindings) {
    bindings.register('verticalSpeed', (e) {
      final body = e.getComponent<CharacterBody3DComponent>();
      // The engine's +Y is down.
      return body == null ? null : -body.velocity.y;
    }, type: AnimatorParameterType.float);
  }

  static const String _group = 'Game';
  static const Color _accent = Color(0xFFF5746F);

  static FieldHint _num(String label, String suffix, {double step = 0.1, int digits = 2, String? description}) =>
      FieldHint(
        label: label,
        description: description,
        scrub: ScrubHint(step: step, fractionDigits: digits, suffix: suffix),
      );

  static FieldDefinition _decimal<T extends Component>(
    String name,
    double Function(T c) read,
    void Function(T c, double v) write, {
    double? min = 0,
  }) => FieldDefinition(
    name: name,
    kind: FieldTypes.decimal,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, (v as num).toDouble()),
    min: min,
  );

  /// [Npc3DComponent].
  static ComponentDefinition<Npc3DComponent> get npc => ComponentDefinition<Npc3DComponent>(
    type: 'Npc3DComponent',
    id: 'npc_3d_4b7a91c2',
    create: Npc3DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'NPC',
      group: _group,
      description:
          'A bystander made from the player\'s model: walks between points of its own near where it '
          'starts, stopping a while at each, and stops to turn and wave when the player comes near '
          "(its animator's planarSpeed and greet).",
      icon: Icons.emoji_people,
      accentColor: _accent,
      fields: {
        'wanderRadius': _num('Wanders within', 'm', description: 'How far from where it starts it walks.'),
        'walkSpeed': _num('Walk', 'm/s'),
        'pause': _num('Pause', 's', description: 'About how long it stands at each point.'),
        'greetDistance': _num('Waves within', 'm', description: 'How near the player comes before it waves.'),
      },
    ),
    fields: [
      _decimal<Npc3DComponent>('wanderRadius', (c) => c.wanderRadius, (c, v) => c.wanderRadius = v),
      _decimal<Npc3DComponent>('walkSpeed', (c) => c.walkSpeed, (c, v) => c.walkSpeed = v),
      _decimal<Npc3DComponent>('pause', (c) => c.pause, (c, v) => c.pause = v),
      _decimal<Npc3DComponent>('greetDistance', (c) => c.greetDistance, (c, v) => c.greetDistance = v),
    ],
  );

  /// [Enemy3DComponent].
  static ComponentDefinition<Enemy3DComponent> get enemy => ComponentDefinition<Enemy3DComponent>(
    type: 'Enemy3DComponent',
    id: 'enemy_3d_9e2d5f61',
    create: Enemy3DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Enemy',
      group: _group,
      description:
          'A fighter made from the player\'s model: waits in its guard; when the player comes in sight '
          'it runs at it and throws chains of punches or kicks from a combo set, and goes back when '
          'led too far. Its blows that come home make the player flinch unless it dodges; it dodges '
          "some of the player's strikes itself, and a Knock Down beside it has the player's blows make "
          "it flinch or knock it down (its animator's planarSpeed, striking, dodging, flinching, a "
          'trigger per strike, and hit, dodge and dodge_back).',
      icon: Icons.sports_kabaddi,
      accentColor: _accent,
      fields: {
        'combosPath': const FieldHint(label: 'Combos', fileExtensions: ['combos.json', 'json']),
        'sightRange': _num('Sees within', 'm', description: 'How near the player comes before it runs at it.'),
        'reach': _num('Strikes within', 'm'),
        'leash': _num('Leash', 'm', description: 'How far from where it started the player may lead it.'),
        'runSpeed': _num('Run', 'm/s'),
        'walkSpeed': _num('Walk back', 'm/s'),
        'rest': _num('Rest', 's', description: 'About how long it keeps its guard between chains.'),
        'dodgeChance': _num(
          'Dodges',
          '',
          step: 0.05,
          description: 'How likely it dodges a strike the player starts near it, 0 to 1.',
        ),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'combosPath',
        kind: FieldTypes.assetRef,
        read: (c) => (c as Enemy3DComponent).combosPath,
        write: (c, v) => (c as Enemy3DComponent).combosPath = v as String,
      ),
      _decimal<Enemy3DComponent>('sightRange', (c) => c.sightRange, (c, v) => c.sightRange = v),
      _decimal<Enemy3DComponent>('reach', (c) => c.reach, (c, v) => c.reach = v),
      _decimal<Enemy3DComponent>('leash', (c) => c.leash, (c, v) => c.leash = v),
      _decimal<Enemy3DComponent>('runSpeed', (c) => c.runSpeed, (c, v) => c.runSpeed = v),
      _decimal<Enemy3DComponent>('walkSpeed', (c) => c.walkSpeed, (c, v) => c.walkSpeed = v),
      _decimal<Enemy3DComponent>('rest', (c) => c.rest, (c, v) => c.rest = v),
      FieldDefinition(
        name: 'dodgeChance',
        kind: FieldTypes.decimal,
        read: (c) => (c as Enemy3DComponent).dodgeChance,
        write: (c, v) => (c as Enemy3DComponent).dodgeChance = (v as num).toDouble(),
        min: 0,
        max: 1,
      ),
    ],
  );

  /// [KnockDown3DComponent].
  static ComponentDefinition<KnockDown3DComponent> get knockDown => ComponentDefinition<KnockDown3DComponent>(
    type: 'KnockDown3DComponent',
    id: 'knock_down_3d_8d2e4f17',
    create: KnockDown3DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Knock Down',
      group: _group,
      description:
          'A punch or kick that lands within reach knocks it down — its Ragdoll goes limp, pushed '
          'away from the striker — and it gets up again after a while; with Blows to fall above 1, '
          "the blows before only stagger it (an Enemy flinches), though a chain's last strike always "
          "knocks it down. A player near it, standing, waves (its animator's greet parameter).",
      icon: Icons.sports_mma,
      accentColor: _accent,
      fields: {
        'reach': _num('Reach', 'm', description: 'How close a blow must land.'),
        'push': _num('Push', 'N s', step: 5, digits: 0, description: 'How hard a blow pushes it over.'),
        'downSeconds': _num('Down for', 's', description: 'How long it lies before it gets up.'),
        'blowsToFall': const FieldHint(
          label: 'Blows to fall',
          description:
              'How many blows in quick succession (each within 1.5 s of the last) knock it down; '
              "the ones before only stagger it. 1 falls at every blow. A chain's last strike always knocks it down.",
        ),
        'greetDistance': _num('Greeted within', 'm', description: 'How near a player waves to it.'),
      },
    ),
    fields: [
      _decimal<KnockDown3DComponent>('reach', (c) => c.reach, (c, v) => c.reach = v),
      _decimal<KnockDown3DComponent>('push', (c) => c.push, (c, v) => c.push = v),
      _decimal<KnockDown3DComponent>('downSeconds', (c) => c.downSeconds, (c, v) => c.downSeconds = v),
      FieldDefinition(
        name: 'blowsToFall',
        kind: FieldTypes.integer,
        read: (c) => (c as KnockDown3DComponent).blowsToFall,
        write: (c, v) => (c as KnockDown3DComponent).blowsToFall = (v as num).toInt(),
        min: 1,
      ),
      _decimal<KnockDown3DComponent>('greetDistance', (c) => c.greetDistance, (c, v) => c.greetDistance = v),
    ],
  );

  static ComponentDefinition<DayNightCycle3DComponent> get dayNight => ComponentDefinition<DayNightCycle3DComponent>(
    type: 'DayNightCycle3DComponent',
    id: 'day_night_cycle_3d_5e0c27a1',
    create: DayNightCycle3DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Day Night Cycle',
      group: _group,
      description:
          'Turns the day over the level: moves the sun (and a dim moon at night) across the sky, '
          'and colours the sky, its light, the fog and the exposure for the time of day; the '
          "level's lamps (point and spot lights) brighten after dark. Put it on the entity with the "
          'Environment.',
      icon: Icons.wb_twilight,
      accentColor: _accent,
      fields: {
        'dayLength': _num('Day', 's', step: 10, digits: 0, description: 'How long a whole day and night takes.'),
        'timeOfDay': _num(
          'Time',
          '',
          step: 0.01,
          description: 'Where in the day it is, 0 to 1: 0 midnight, 0.25 sunrise, 0.5 noon, 0.75 sunset.',
        ),
        'running': const FieldHint(label: 'Running', description: 'Off, the time stays where it is.'),
        'sunHeight': _num('Sun height', 'rad', description: 'How high the sun climbs at noon.'),
        'sunTurn': _num('Sun turn', 'rad', description: 'Which way the sun rises: its path turned about the vertical.'),
        'lampsByDay': _num(
          'Lamps by day',
          '×',
          step: 0.05,
          description: "How bright the level's lamps are at noon, against their full brightness at night.",
        ),
      },
    ),
    fields: [
      _decimal<DayNightCycle3DComponent>('dayLength', (c) => c.dayLength, (c, v) => c.dayLength = v),
      _decimal<DayNightCycle3DComponent>('timeOfDay', (c) => c.timeOfDay, (c, v) => c.timeOfDay = v),
      FieldDefinition(
        name: 'running',
        kind: FieldTypes.boolean,
        read: (c) => (c as DayNightCycle3DComponent).running,
        write: (c, v) => (c as DayNightCycle3DComponent).running = v as bool,
      ),
      _decimal<DayNightCycle3DComponent>('sunHeight', (c) => c.sunHeight, (c, v) => c.sunHeight = v),
      _decimal<DayNightCycle3DComponent>('sunTurn', (c) => c.sunTurn, (c, v) => c.sunTurn = v, min: null),
      _decimal<DayNightCycle3DComponent>('lampsByDay', (c) => c.lampsByDay, (c, v) => c.lampsByDay = v),
    ],
  );

  /// [Spin3DComponent].
  static ComponentDefinition<Spin3DComponent> get spin => ComponentDefinition<Spin3DComponent>(
    type: 'Spin3DComponent',
    id: 'spin_3d_9a41d6e3',
    create: Spin3DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Spin',
      group: _group,
      description: 'Turns its entity about the vertical, on the spot, from the turn it was placed with.',
      icon: Icons.threesixty,
      accentColor: _accent,
      fields: {'speed': _num('Speed', 'rad/s', description: 'Turns a second; less than 0 turns the other way.')},
    ),
    fields: [_decimal<Spin3DComponent>('speed', (c) => c.speed, (c, v) => c.speed = v, min: null)],
  );
}

final class _GameComponentsExtension implements RefreshableExtension {
  const _GameComponentsExtension();

  @override
  String get id => 'just_third_person_template_game';

  @override
  void install(EngineContext context) {
    context.definitions.registerAll(GameComponents.definitions, ifAbsent: true);
    context.migrations.renamedTypes.addAll(GameComponents.renamedTypes);
    GameComponents.registerAnimatorBindings(context.animatorBindings);
  }

  @override
  void refresh(EngineContext context) => context.definitions.refresh(GameComponents.definitions);
}

// ── Day and night ─────────────────────────────────────────────────────────────

/// A day and night over the level. On the entity with the level's
/// [EnvironmentComponent]; [DayNightCycle3DSystem] runs it.
class DayNightCycle3DComponent extends Component {
  /// A day [dayLength] seconds long, starting at [timeOfDay].
  DayNightCycle3DComponent({
    this.dayLength = 240,
    this.timeOfDay = 0.3,
    this.running = true,
    this.sunHeight = 1.15,
    this.sunTurn = 0.6,
    this.lampsByDay = 0.35,
  });

  /// How long a whole day and night takes, in seconds.
  double dayLength;

  /// Where in the day it is, 0 to 1: 0 midnight, 0.25 sunrise, 0.5 noon,
  /// 0.75 sunset. Saved as the time the level starts at.
  double timeOfDay;

  /// Whether the time moves on.
  bool running;

  /// How high the sun climbs at noon, radians above the horizon.
  double sunHeight;

  /// The sun's path turned about the vertical, radians: which way it rises.
  double sunTurn;

  /// How bright the level's lamps are at noon, against their full
  /// brightness (the scene's) at night.
  double lampsByDay;

  // Runtime: each lamp's brightness as the scene set it.
  final Map<Light3DComponent, double> _lamps = {};
}

/// One moment of the day's colours.
class _Sky {
  const _Sky(
    this.t, {
    required this.zenith,
    required this.horizon,
    required this.ground,
    required this.background,
    required this.ambientSky,
    required this.ambientGround,
    required this.fog,
    required this.fogDensity,
    required this.exposure,
    required this.sun,
    required this.moon,
  });

  /// When in the day, 0 to 1.
  final double t;
  final Color zenith, horizon, ground, background, ambientSky, ambientGround, fog;
  final double fogDensity, exposure;

  /// The sun's and the moon's colours.
  final Color sun, moon;
}

/// Runs every [DayNightCycle3DComponent]: moves its time on, aims the level's sun
/// (its first directional light) and colours its environment, and dims the
/// lamps by day.
class DayNightCycle3DSystem extends System {
  @override
  List<Type> get requiredComponents => const [DayNightCycle3DComponent];

  // The day's colours, midnight to midnight.
  static const List<_Sky> _day = [
    _Sky(0.0,
        zenith: Color(0xFF040817), horizon: Color(0xFF1A2244), ground: Color(0xFF0A0D16),
        background: Color(0xFF03050C), ambientSky: Color(0xFF34406A), ambientGround: Color(0xFF15161F),
        fog: Color(0xFF151C33), fogDensity: 0.008, exposure: 0.95,
        sun: Color(0xFFFFB37A), moon: Color(0xFFA9BCFF)),
    _Sky(0.21,
        zenith: Color(0xFF0B1433), horizon: Color(0xFF3B3560), ground: Color(0xFF12141E),
        background: Color(0xFF070A18), ambientSky: Color(0xFF4A5684), ambientGround: Color(0xFF1E1C26),
        fog: Color(0xFF2B2E4E), fogDensity: 0.008, exposure: 0.95,
        sun: Color(0xFFFF9A62), moon: Color(0xFFA9BCFF)),
    _Sky(0.27,
        zenith: Color(0xFF2A3F7C), horizon: Color(0xFFFF9C6B), ground: Color(0xFF2A2530),
        background: Color(0xFF1C2244), ambientSky: Color(0xFF9A93B8), ambientGround: Color(0xFF4C3C40),
        fog: Color(0xFFD9A891), fogDensity: 0.007, exposure: 1.0,
        sun: Color(0xFFFFB27E), moon: Color(0xFFA9BCFF)),
    _Sky(0.36,
        zenith: Color(0xFF2F64C4), horizon: Color(0xFFBCD8F0), ground: Color(0xFF424A5C),
        background: Color(0xFF2A4C8A), ambientSky: Color(0xFF94ABCB), ambientGround: Color(0xFF474A52),
        fog: Color(0xFFB4C8DC), fogDensity: 0.0035, exposure: 0.95,
        sun: Color(0xFFFFEBD0), moon: Color(0xFFA9BCFF)),
    _Sky(0.5,
        zenith: Color(0xFF2A6FD6), horizon: Color(0xFFAED6F8), ground: Color(0xFF4A5568),
        background: Color(0xFF2C5CA8), ambientSky: Color(0xFF9AB3D4), ambientGround: Color(0xFF4C5059),
        fog: Color(0xFFB2CAE2), fogDensity: 0.003, exposure: 0.95,
        sun: Color(0xFFFFF6E6), moon: Color(0xFFA9BCFF)),
    _Sky(0.64,
        zenith: Color(0xFF2C5EB8), horizon: Color(0xFFD0CCC6), ground: Color(0xFF474C5A),
        background: Color(0xFF284A86), ambientSky: Color(0xFF98A8C2), ambientGround: Color(0xFF4E4B4F),
        fog: Color(0xFFBDBDC0), fogDensity: 0.004, exposure: 0.95,
        sun: Color(0xFFFFE2B8), moon: Color(0xFFA9BCFF)),
    _Sky(0.73,
        zenith: Color(0xFF1B2552), horizon: Color(0xFFE8906E), ground: Color(0xFF2C2430),
        background: Color(0xFF141A38), ambientSky: Color(0xFF8C8EB4), ambientGround: Color(0xFF3E3640),
        fog: Color(0xFF6C6A88), fogDensity: 0.006, exposure: 1.0,
        sun: Color(0xFFFF9A66), moon: Color(0xFFA9BCFF)),
    _Sky(0.79,
        zenith: Color(0xFF0A1230), horizon: Color(0xFF8A6A96), ground: Color(0xFF161B28),
        background: Color(0xFF0A0F1E), ambientSky: Color(0xFF8EA2C8), ambientGround: Color(0xFF34303E),
        fog: Color(0xFF4C5878), fogDensity: 0.006, exposure: 1.0,
        sun: Color(0xFFFF8A5C), moon: Color(0xFFA9BCFF)),
    _Sky(1.0,
        zenith: Color(0xFF040817), horizon: Color(0xFF1A2244), ground: Color(0xFF0A0D16),
        background: Color(0xFF03050C), ambientSky: Color(0xFF34406A), ambientGround: Color(0xFF15161F),
        fog: Color(0xFF151C33), fogDensity: 0.008, exposure: 0.95,
        sun: Color(0xFFFFB37A), moon: Color(0xFFA9BCFF)),
  ];

  /// The sun's brightness at noon, and the moon's at midnight.
  static const double sunLight = 1.45, moonLight = 0.32;

  final Quaternion _q = Quaternion.identity();
  final Vector3 _forward = Vector3(0, 0, 1), _dir = Vector3.zero(), _axis = Vector3.zero();

  @override
  void update(double deltaTime) {
    // Only while the world plays: a scene being edited keeps the sky and
    // the lamps it was saved with.
    if (deltaTime <= 0) return;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final cycle = entity.getComponent<DayNightCycle3DComponent>()!;
      if (cycle.running && cycle.dayLength > 0) {
        cycle.timeOfDay = (cycle.timeOfDay + deltaTime / cycle.dayLength) % 1.0;
      }
      apply(cycle, entity.getComponent<EnvironmentComponent>() ?? _first<EnvironmentComponent>());
    }
  }

  T? _first<T extends Component>() {
    for (final e in world.query([T])) {
      return e.getComponent<T>();
    }
    return null;
  }

  /// Sets the sky, the sun and the lamps for [cycle]'s time of day.
  void apply(DayNightCycle3DComponent cycle, EnvironmentComponent? environment) {
    final t = cycle.timeOfDay % 1.0;
    // The two moments either side, eased between.
    var i = 0;
    while (i < _day.length - 2 && _day[i + 1].t <= t) {
      i++;
    }
    final a = _day[i], b = _day[i + 1];
    final x = ((t - a.t) / (b.t - a.t)).clamp(0.0, 1.0);
    final u = x * x * (3 - 2 * x);
    Color c(Color p, Color q) => Color.lerp(p, q, u)!;
    double d(double p, double q) => lerpDouble(p, q, u)!;

    if (environment != null) {
      environment
        ..zenith = c(a.zenith, b.zenith)
        ..horizon = c(a.horizon, b.horizon)
        ..ground = c(a.ground, b.ground)
        ..background = c(a.background, b.background)
        ..ambientSky = c(a.ambientSky, b.ambientSky)
        ..ambientGround = c(a.ambientGround, b.ambientGround)
        ..fogColor = c(a.fog, b.fog)
        ..fogDensity = d(a.fogDensity, b.fogDensity)
        ..exposure = d(a.exposure, b.exposure);
    }

    // The sun: up at 0.25, highest at noon, down at 0.75; below the
    // horizon the moon, across the sky from it, lights the night.
    final altitude = math.sin(2 * math.pi * (t - 0.25));
    final elevation = cycle.sunHeight * altitude;
    final azimuth = cycle.sunTurn + math.pi * (t - 0.25) * 2;
    // Toward the sun from the ground (the scene's Y is down: up is -Y).
    final ce = math.cos(elevation);
    final sx = ce * math.cos(azimuth), sy = -math.sin(elevation), sz = ce * math.sin(azimuth);
    final day = altitude > 0;
    // The light comes from the sun (or the moon) toward the ground.
    if (day) {
      _dir.setValues(-sx, -sy, -sz);
    } else {
      _dir.setValues(sx, sy, sz);
    }
    // Never quite flat: a low sun still shines a little down.
    if (_dir.y < 0.08) _dir.y = 0.08;
    _dir.normalize();
    final rise = (altitude.abs() / 0.18).clamp(0.0, 1.0);
    final glow = rise * rise * (3 - 2 * rise);

    final sun = _sun();
    if (sun != null) {
      final (light, transform) = sun;
      light
        ..color = day ? c(a.sun, b.sun) : c(a.moon, b.moon)
        ..intensity = (day ? sunLight * math.pow(altitude, 0.6) : moonLight * math.pow(-altitude, 0.6)) * glow;
      transform.setRotation(_aim(_dir));
    }

    // The lamps: full at night, dimmer by day.
    final daylight = math.max(0.0, altitude);
    final lamps = lerpDouble(1.0, cycle.lampsByDay, math.min(1.0, daylight * 2.5))!;
    for (final e in world.query([Light3DComponent])) {
      final light = e.getComponent<Light3DComponent>()!;
      if (light.kind == Light3DKind.directional) continue;
      final base = cycle._lamps.putIfAbsent(light, () => light.intensity);
      light.intensity = base * lamps;
    }
  }

  /// The level's sun: its first directional light, and where it is.
  (Light3DComponent, TransformComponent)? _sun() {
    for (final e in world.query([Light3DComponent, TransformComponent])) {
      final light = e.getComponent<Light3DComponent>()!;
      if (light.kind == Light3DKind.directional) return (light, e.getComponent<TransformComponent>()!);
    }
    return null;
  }

  /// The turn that points the forward axis (+Z, along which a directional
  /// light shines) along [dir].
  Quaternion _aim(Vector3 dir) {
    final dot = _forward.dot(dir).clamp(-1.0, 1.0);
    if (dot < -0.9999) {
      _q.setAxisAngle(1, 0, 0, math.pi);
      return _q;
    }
    _forward.crossInto(dir, _axis);
    if (_axis.lengthSquared < 1e-12) {
      _q.setValues(0, 0, 0, 1);
      return _q;
    }
    _axis.normalize();
    _q.setAxisAngle(_axis.x, _axis.y, _axis.z, math.acos(dot));
    return _q;
  }
}

// ── Spinning ──────────────────────────────────────────────────────────────────

/// Turns its entity about the vertical at [speed]; [Spin3DSystem] runs it.
class Spin3DComponent extends Component {
  /// Turning [speed] radians a second.
  Spin3DComponent({this.speed = 0.6});

  /// Turns a second, radians; less than 0 turns the other way.
  double speed;

  // Runtime: the turn it was placed with, and how far it has turned since.
  Quaternion? _placed;
  double _angle = 0;
}

/// Turns every [Spin3DComponent].
class Spin3DSystem extends System {
  @override
  List<Type> get requiredComponents => const [TransformComponent, Spin3DComponent];

  final Quaternion _turn = Quaternion.identity();

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final spin = entity.getComponent<Spin3DComponent>()!;
      final transform = entity.getComponent<TransformComponent>()!;
      final placed = spin._placed ??= (Quaternion.identity()..setFrom(_rotationOf(transform)));
      spin._angle = (spin._angle + spin.speed * deltaTime) % (2 * math.pi);
      // About the vertical, then as it was placed.
      _turn
        ..setAxisAngle(0, 1, 0, spin._angle)
        ..multiply(placed);
      transform.setRotation(_turn);
    }
  }

  final Quaternion _scratch = Quaternion.identity();
  Quaternion _rotationOf(TransformComponent t) {
    t.rotationInto(_scratch);
    return _scratch;
  }
}

/// Something a blow knocks down: a punch or kick landing within [reach]
/// makes its [Ragdoll3DComponent] go limp, pushed away from the striker,
/// and it gets up [downSeconds] later. With [blowsToFall] above 1 it takes
/// that many blows in quick succession to fall — the ones before stagger it
/// ([Staggered3DEvent]: an enemy flinches) — though a chain's last strike
/// always knocks it down. While [evading] (dodging), blows miss it. A player
/// standing within [greetDistance] of it waves (the player's animator
/// `greet` parameter).
class KnockDown3DComponent extends Component {
  /// Knocked down within [reach] metres.
  KnockDown3DComponent({
    this.reach = 1.8,
    this.push = 90,
    this.downSeconds = 3,
    this.greetDistance = 4,
    this.blowsToFall = 1,
  });

  /// Blows count as in quick succession when each lands within this many
  /// seconds of the last.
  static const double quickSuccession = 1.5;

  /// How close a blow must land, metres.
  double reach;

  /// How hard a blow pushes it over, N s.
  double push;

  /// How long it lies before it gets up, seconds.
  double downSeconds;

  /// How near a player waves to it, metres.
  double greetDistance;

  /// How many blows in quick succession knock it down; 1 falls at every
  /// blow.
  int blowsToFall;

  /// Whether blows miss it now (runtime): set by what moves it while it
  /// dodges.
  bool evading = false;

  // Runtime: how long it has left to lie; the blows taken in a row, and how
  // long since the last.
  double _down = 0;
  int _blows = 0;
  double _sinceBlow = double.infinity;

  /// The blows it has taken in quick succession, not yet knocked down
  /// (runtime).
  int get blows => _sinceBlow <= quickSuccession ? _blows : 0;
}

/// A blow landed on [entity] (a [KnockDown3DComponent]) without knocking it
/// down: it staggers.
final class Staggered3DEvent extends GameEvent {
  /// [entity] staggered by [striker]'s blow, the [blows]th in quick
  /// succession.
  Staggered3DEvent(this.entity, this.striker, this.blows);

  /// Who was hit.
  final Entity entity;

  /// Who struck.
  final Entity striker;

  /// How many blows it has taken in quick succession, this one included.
  final int blows;
}

/// Knocks [KnockDown3DComponent]s down — or staggers them — when a blow
/// lands near them (`StrikeHit3DEvent`), gets them up again, and has a
/// player near one standing wave.
class KnockDown3DSystem extends System {
  @override
  List<Type> get requiredComponents => const [TransformComponent, KnockDown3DComponent, Ragdoll3DComponent];

  EventSubscription? _hits;

  @override
  void onAddedToWorld() {
    _hits = world.events.on<StrikeHit3DEvent>(_hit);
  }

  @override
  void onRemovedFromWorld() {
    _hits?.cancel();
    _hits = null;
  }

  void _hit(StrikeHit3DEvent e) {
    final from = e.player.getComponent<TransformComponent>()?.position;
    if (from == null) return;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final ragdoll = entity.getComponent<Ragdoll3DComponent>()!;
      final knock = entity.getComponent<KnockDown3DComponent>()!;
      if (ragdoll.isLimp || knock.evading) continue;
      final at = entity.getComponent<TransformComponent>()!.position;
      final away = Vector3(at.x - from.x, 0, at.z - from.z);
      final distance = away.length;
      if (distance > knock.reach) continue;
      if (distance > 1e-6) away.scale(1 / distance);
      // Not yet its fall (and not a chain's last strike): it staggers.
      knock
        .._blows = knock.blows + 1
        .._sinceBlow = 0;
      if (knock._blows < knock.blowsToFall && e.strike.next != null) {
        world.events.fire(Staggered3DEvent(entity, e.player, knock._blows));
        continue;
      }
      knock._blows = 0;
      // Away from the striker, and a little up (the engine's +Y is down).
      ragdoll.goLimp(
        impulse: Vector3(away.x * knock.push, -0.3 * knock.push, away.z * knock.push),
        bone: 'chest',
      );
      knock._down = knock.downSeconds;
    }
  }

  @override
  void update(double deltaTime) {
    var greet = 0.0;
    final player = world.findEntityByName('Player');
    final near = player?.getComponent<TransformComponent>()?.position;
    for (final entity in entities) {
      if (!entity.isActiveInHierarchy) continue;
      final ragdoll = entity.getComponent<Ragdoll3DComponent>()!;
      final knock = entity.getComponent<KnockDown3DComponent>()!;
      knock._sinceBlow += deltaTime;
      if (ragdoll.isLimp) {
        knock._down -= deltaTime;
        if (knock._down <= 0) ragdoll.recover();
        continue;
      }
      final at = entity.getComponent<TransformComponent>()!.position;
      if (near != null) {
        final dx = at.x - near.x, dz = at.z - near.z;
        if (dx * dx + dz * dz < knock.greetDistance * knock.greetDistance) greet = 1;
      }
    }
    player?.getComponent<AnimatorComponent>()?.parameters['greet'] = greet;
  }
}

/// The player's moods, for its animator: out of breath standing still after a
/// sprint (the `winded` parameter, true while it gets its breath back),
/// dejected as it is put back after a fall (the `dejected` trigger), and
/// which of its two jumps it takes next (`jumpVariant`, 0 or 1, turned over
/// as each jump lands).
class PlayerMood3DSystem extends System {
  /// Sprinting this long (seconds) winds the player.
  static const double sprintToWind = 1.5;

  /// How long (seconds) a winded player stands getting its breath back, unless
  /// it moves first.
  static const double windedFor = 4.0;

  /// Slower than this (m/s) along the ground is standing still.
  static const double still = 0.3;

  @override
  List<Type> get requiredComponents => const [ThirdPersonControllerComponent, AnimatorComponent];

  EventSubscription? _respawns;

  // Per player: how long it has sprinted, how long it has left winded, whether
  // it was in a jump at the last step, and which jump it takes next.
  final Map<Entity, ({double sprinted, double winded, bool jumping, double jump})> _moods = {};

  @override
  void onAddedToWorld() {
    _respawns = world.events.on<PlayerRespawn3DEvent>((e) {
      _moods.remove(e.player);
      final animator = e.player.getComponent<AnimatorComponent>();
      animator?.parameters['winded'] = false;
      animator?.setTrigger('dejected');
    });
  }

  @override
  void onRemovedFromWorld() {
    _respawns?.cancel();
    _respawns = null;
  }

  @override
  void update(double deltaTime) {
    if (deltaTime <= 0) return;
    for (final entity in entities) {
      final control = entity.getComponent<ThirdPersonControllerComponent>()!;
      final striking = entity.getComponent<ThirdPersonCombatComponent>()?.isStriking ?? false;
      final speed = control.planarSpeed;
      final onFeet = control.isGrounded && !control.isJumping && !control.isCrouching && !striking;
      var (:sprinted, :winded, :jumping, :jump) = _moods[entity] ?? (sprinted: 0.0, winded: 0.0, jumping: false, jump: 0.0);
      // A jump over: the other one next time.
      if (jumping && !control.isJumping) jump = 1 - jump;
      jumping = control.isJumping;
      // Sprinting: faster than half way from its walk to its sprint.
      if (control.isGrounded && speed > (control.walkSpeed + control.sprintSpeed) / 2) {
        sprinted += deltaTime;
        winded = 0;
      } else if (onFeet && speed < still && sprinted >= sprintToWind) {
        // Stopped after a long enough sprint.
        sprinted = 0;
        winded = windedFor;
      } else {
        // Walking, or stopped after a short dash: the sprint wears off.
        sprinted = math.max(0, sprinted - deltaTime);
        winded = onFeet && speed < still ? math.max(0, winded - deltaTime) : 0;
      }
      _moods[entity] = (sprinted: sprinted, winded: winded, jumping: jumping, jump: jump);
      entity.getComponent<AnimatorComponent>()!.parameters
        ..['winded'] = winded > 0
        ..['jumpVariant'] = jump;
    }
    _moods.removeWhere((entity, _) => !entity.isAlive);
  }
}
