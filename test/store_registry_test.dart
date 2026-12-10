// The Asset Store's generated registries — the editor modules and engine
// extensions the installed items bring — must match just_store.lock.json:
// a stale file registers the wrong modules, or misses a kit's components.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_asset_store/just_asset_store.dart';

void main() {
  test("the store's generated files match the lockfile", () {
    expect(
      StoreRegistry.outdated(StoreProject('.')),
      isEmpty,
      reason: 'Run `dart run just_asset_store:just_plugin store generate`.',
    );
  });

  test('the first-party packages are listed as store items', () {
    final items = StoreProject('.').readLock().items;
    expect(
      items.keys,
      containsAll([
        'just_asset_store',
        'just_game_engine_editor',
        'just_animator_editor',
        'just_rig_editor',
        'just_third_person_kit',
        'just_world_builder_kit',
      ]),
    );
    // 3D graphics and physics are the engine's own now (Graphics3D,
    // Physics3D), and editing them the editor's own, not store items.
    expect(items.keys, isNot(contains('just_graphics_engine')));
    expect(items.keys, isNot(contains('just_graphics_editor')));
    expect(items.keys, isNot(contains('just_physics_3d')));
    expect(items.keys, isNot(contains('just_jolt')));
    // The editor itself: never uninstalled.
    for (final id in ['just_asset_store', 'just_game_engine_editor']) {
      expect(items[id]!.system, isTrue, reason: id);
      expect(items[id]!.kind, ItemKind.editorExtension, reason: id);
    }
    expect(items['just_third_person_kit']!.kind, ItemKind.kit);
    expect(items['just_third_person_kit']!.isDevDependency, isFalse);
    expect(items['just_world_builder_kit']!.kind, ItemKind.kit);
    expect(items['just_world_builder_kit']!.isDevDependency, isFalse);
    // The Animator, for the player's state machine: an editor tool only.
    expect(items['just_animator_editor']!.kind, ItemKind.editorExtension);
    expect(items['just_animator_editor']!.isDevDependency, isTrue);
    expect(items['just_rig_editor']!.kind, ItemKind.editorExtension);
    expect(items['just_rig_editor']!.isDevDependency, isTrue);
  });

  test('the registries list what the game and the editor use', () {
    final extensions = File(
      'lib/game/store_extensions.g.dart',
    ).readAsStringSync();
    expect(extensions, contains('ThirdPersonKit.extension'));
    // 3D graphics comes with the engine (EngineConfig.graphics3D).
    expect(extensions, isNot(contains('Graphics')));
    final modules = File('lib/editor/store_modules.g.dart').readAsStringSync();
    for (final name in ['ThirdPersonModule()', 'WorldBuilderModule()']) {
      expect(modules, contains(name));
    }
    // The editor brings its 3D graphics side itself.
    expect(modules, isNot(contains('Graphics')));
  });
}
