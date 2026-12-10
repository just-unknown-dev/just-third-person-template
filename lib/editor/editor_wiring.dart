// What the editor needs from the game, made where a hot reload can redo it.
//
// lib/main_editor.dart runs once. A hot reload swaps the code but runs
// nothing again — not main, not a constructor, not a static initializer — so
// anything main hands the editor from code (the modules, the game's
// extensions and systems) would stay as it was at launch. The editor calls
// EditorWiring.wire after every hot reload instead
// (JustGameEditorPlugin.register's onReassemble), and main uses the same
// functions, so both see the code as it now is.
//
// Developer-only, like everything under lib/editor/: lib/main.dart never
// imports it (test/release_imports_test.dart checks), so none of it ships.
//
// ignore_for_file: depend_on_referenced_packages

import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';

import '../game/third_person_game.dart';
import 'store_modules.g.dart';

/// The editor's view of the game, for launch and for every hot reload.
abstract final class EditorWiring {
  /// The editor's modules, as the code now makes them.
  ///
  /// The Asset Store (the shop button under the transform tools, or
  /// Ctrl+Shift+G), to install art, sound, editor tools and kits, is part of
  /// the editor itself, so a broken generated file can never take it down.
  ///
  /// storeModules() is every module the installed store items bring, in
  /// the order their manifests ask for (lib/editor/store_modules.g.dart,
  /// generated from just_store.lock.json). Out of the box:
  /// - ThirdPersonModule teaches the editor this genre: the kit's pieces
  ///   (the player, coins, moving platforms, checkpoints, kill zones) as
  ///   prefabs in a 3D scene's viewport menu, their scene-tree icons and
  ///   markers, and the moving platforms' travel.
  /// The editor itself shows and checks the 3D bodies and colliders (it
  /// does so for any project whose engine has 3D physics), and brings its
  /// 3D graphics side for any project whose engine has 3D graphics, as this
  /// one does: models in the Assets dock, pictured and dropped into 3D
  /// scenes, picking by triangles, light and camera aids, and inspector
  /// sections for the 3D components.
  ///
  /// Your own game's module goes here too, alongside them.
  static List<EditorModule> modules() => [...storeModules()];

  /// After a hot reload: everything main set up from code, set up again
  /// from the code as it now is. Each step adds or replaces by key, so
  /// running it again changes nothing that did not change.
  ///
  /// Still needs a hot restart (R): a changed argument of a system or
  /// module that is already running, and anything in
  /// [ThirdPersonGame.config] other than its extensions.
  static void wire(Engine engine, JustGameEditorPlugin plugin) {
    // An extension added to the game since launch (one already installed is
    // refreshed by the editor itself).
    engine.context.installAll(ThirdPersonGame.extensions);
    ThirdPersonGame.addMissingSystems(engine);
    plugin.syncModules(modules());
  }
}
