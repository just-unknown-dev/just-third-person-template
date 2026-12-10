// The editor's view of the game, made again after each hot reload.
//
// A hot reload runs nothing again — not main, not a constructor — so what
// lib/main_editor.dart hands the editor from code goes through
// EditorWiring, which the editor runs after every reload. Running it again
// must add what the code added and change nothing else.

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_third_person_kit/just_third_person_kit.dart';
import 'package:just_third_person_template/editor/editor_wiring.dart';
import 'package:just_third_person_template/game/third_person_game.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late JustGameEditorPlugin plugin;
  var wired = 0;

  setUp(() async {
    // As lib/main_editor.dart boots it: no level (the editor opens scenes
    // itself), not started.
    final game = await ThirdPersonGame.start(level: null, run: false);
    addTearDown(game.dispose);
    engine = game.engine;
    wired = 0;
    plugin = JustGameEditorPlugin(
      engine: engine,
      modules: EditorWiring.modules(),
      onReassemble: (p) {
        wired++;
        EditorWiring.wire(engine, p);
      },
    );
    addTearDown(plugin.dispose);
  });

  test('the editor has the store and every module the store items bring', () {
    expect(
      [for (final m in plugin.scope.modules.all) m.id],
      [
        'world_builder',
        'just_third_person_kit',
        'just.animator_editor',
        'just.rig_editor',
      ],
    );
    // The Asset Store and the 3D graphics side are the editor's own: the
    // store in every game's editor, graphics because the game has 3D
    // graphics.
    expect([
      for (final m in plugin.scope.modules.builtIns) m.id,
    ], containsAll(['asset_store', 'graphics']));
  });

  test('wiring again changes nothing that did not change', () {
    final systems = [...engine.world.systems];
    final modules = [...plugin.scope.modules.all];

    EditorWiring.wire(engine, plugin);
    EditorWiring.wire(engine, plugin);

    expect(engine.world.systems, systems, reason: 'no system twice');
    expect(plugin.scope.modules.all, modules, reason: 'the same instances');
  });

  test('a system the game added since launch starts running', () {
    // As if Pickup3DSystem had been added to ThirdPersonGame.systems after
    // launch.
    final pickups = engine.world.systems.whereType<Pickup3DSystem>().single;
    engine.world.removeSystem(pickups);

    EditorWiring.wire(engine, plugin);

    expect(engine.world.systems.whereType<Pickup3DSystem>(), hasLength(1));
  });

  test('a module taken out of the code leaves; one put back joins', () {
    final ids = [for (final m in plugin.scope.modules.all) m.id];
    final last = ids.last;
    plugin.scope.modules.unregister(last);

    EditorWiring.wire(engine, plugin);

    expect([for (final m in plugin.scope.modules.all) m.id], ids);
  });

  test("the editor's hot reload runs the wiring", () {
    final controller = engine.world.systems
        .whereType<ThirdPersonControllerSystem>()
        .single;
    engine.world.removeSystem(controller);

    plugin.reassemble();

    expect(wired, 1);
    expect(
      engine.world.systems.whereType<ThirdPersonControllerSystem>(),
      hasLength(1),
    );
  });
}
