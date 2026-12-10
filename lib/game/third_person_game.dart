import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_world_builder_kit/just_world_builder_kit.dart';

import 'game_audio.dart';
import 'game_components.dart';
import 'store_extensions.g.dart';

/// The game: its engine, set up for 3D, with the level loaded and the
/// coins counted.
final class ThirdPersonGame {
  ThirdPersonGame._(this.engine, this.totalCoins) {
    _coinEvents = engine.world.events.on<PickupCollected3DEvent>((e) => coins.value += e.value);
  }

  /// The level the game starts on.
  static const String firstLevel = 'assets/scenes/level_01.scene.json';

  /// The game's controls.
  static const String inputAsset = 'assets/input/game.input.json';

  /// What the game teaches its engine: every component a level can contain
  /// (the engine's own are always there).
  ///
  /// [storeExtensions] is what the installed Asset Store items teach the
  /// engine (lib/game/store_extensions.g.dart, generated from
  /// just_store.lock.json): out of the box the kit's pieces
  /// (just_third_person_kit); 3D graphics and 3D physics come with the
  /// engine ([config]'s `services`). A level that
  /// uses a component with no
  /// definition refuses to load, naming it — so a game that adds its own
  /// components adds an extension for them here.
  static const extensions = <ContextExtension>[
    ...storeExtensions,
    // The game's own extensions go here, after the store's: its day and
    // night, and things that spin (game_components.dart).
    GameComponents.extension,
  ];

  /// What the engine knows ([extensions]) and runs: 3D graphics ([device]
  /// stands in for the GPU in tests), 3D physics on Jolt ([physics] stands in for it in tests; Jolt
  /// is built because pubspec.yaml asks, `hooks: user_defines: just_jolt`)
  /// — and of the engine's own systems, the ones a 3D game uses: no 2D
  /// physics, no level maps.
  static EngineConfig config({Physics3DEngine? physics, GpuDevice? device}) => EngineConfig(
    extensions: extensions,
    services: [Graphics3D(device: device), Physics3D(engine: physics)],
    // The engine still makes a 2D physics engine; with no 2D physics
    // system nothing steps it, and the pure-Dart one loads no native code.
    createPhysics: Physics2DEngine.pureDart,
    defaultSystems: const {
      DefaultSystem.input,
      // Sound sources, the listener, the music: see GameAudioSystem too.
      DefaultSystem.audio,
      DefaultSystem.rendering,
      // Animators and timelines: the player's moves, jump and crouch.
      DefaultSystem.animation,
      DefaultSystem.timelines,
      // Still sprites and sprite clips, should a level place any.
      DefaultSystem.sprites,
      DefaultSystem.cameras,
    },
  );

  /// The game's own systems, made for [engine]: the kits' — the character
  /// controller, the camera's controls, pickups, moving platforms,
  /// checkpoints; what the world builder's pieces need — and the sounds the
  /// play makes ([GameAudioSystem]). A system the game adds goes here.
  static List<System> systems(Engine engine) => [
    ...ThirdPersonKit.systems(input: engine.input, camera: engine.camera.mainCamera),
    ...WorldBuilderKit.systems(),
    GameAudioSystem(engine.audio),
    ...GameComponents.systems(),
  ];

  /// Adds the game's own systems ([systems]) to the engine's standard ones
  /// ([config]'s `defaultSystems`, added as the engine initialized).
  static void registerSystems(Engine engine) => systems(engine).forEach(engine.world.addSystem);

  /// Adds those of [systems] whose kind the engine's world does not have
  /// yet. The editor calls this after a hot reload, so a system just added
  /// to the game runs without a restart; one already there keeps running,
  /// state and all — a changed constructor argument needs a hot restart.
  static void addMissingSystems(Engine engine) {
    final running = {for (final s in engine.world.systems) s.runtimeType};
    for (final system in systems(engine)) {
      if (!running.contains(system.runtimeType)) engine.world.addSystem(system);
    }
  }

  /// Builds the engine, loads the controls and [level], and starts it
  /// (unless [run] is false: a test steps it itself, the editor starts it
  /// once it is attached). With [level] null no level is loaded: the
  /// editor opens scenes itself. [physics] and [device] stand in for Jolt
  /// and the GPU in tests.
  static Future<ThirdPersonGame> start({
    String? level = firstLevel,
    Physics3DEngine? physics,
    GpuDevice? device,
    AssetBundle? bundle,
    bool run = true,
  }) async {
    final engine = Engine(config: config(physics: physics, device: device));
    await engine.initialize();
    engine.input.loadAsset(await loadControls(bundle ?? rootBundle));
    // A click on the game holds the mouse for looking (Windows), in the game
    // and in the editor's play-test alike; Escape lets go.
    engine.input.lockPointerOnClick = true;
    // The camera follows the player once per rendered frame, smooth at any
    // frame rate.
    engine.camera.brain.updateMode = CameraUpdateMode.frame;
    registerSystems(engine);
    if (level != null) {
      await SceneLoader.loadAsset(engine.world, level);
      // Its terrains and tiles read, so they are solid from the first step.
      await WorldBuilderKit.ready(engine.world);
    }
    final coins = engine.world.query([Pickup3DComponent]).length;
    if (run) engine.start();
    return ThirdPersonGame._(engine, coins);
  }

  /// Reads the controls ([inputAsset]).
  static Future<InputActionAsset> loadControls(AssetBundle bundle) async =>
      InputActionAsset.parse(await bundle.loadString(inputAsset));

  /// The running engine.
  final Engine engine;

  /// How many coins the level has (none when it was started without one).
  final int totalCoins;

  /// How many have been taken.
  final ValueNotifier<int> coins = ValueNotifier(0);

  EventSubscription? _coinEvents;

  /// Why 3D isn't drawn here, or null when it is.
  String? get unsupportedReason => engine.graphics3D?.unsupportedReason;

  /// The camera the player turns.
  Entity? get camera => engine.world.findEntityByName('Camera');

  /// Moves the camera in ([steps] > 0) or out, as a mouse wheel does.
  void zoom(double steps) {
    final orbit = camera?.getComponent<OrbitFollowComponent>();
    if (orbit == null) return;
    orbit.distance = (orbit.distance * (1 - steps * 0.1)).clamp(orbit.minDistance, orbit.maxDistance);
  }

  /// Stops the game and lets everything go.
  Future<void> dispose() async {
    _coinEvents?.cancel();
    coins.dispose();
    await engine.dispose();
  }
}
