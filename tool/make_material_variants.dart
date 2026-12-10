// Writes the arena's panel as one material and its variants, and draws the
// showcase arena with them: assets/materials/arena_panel*.material.json and
// the `material` of the arena's pieces in
// assets/scenes/showcase_3d.scene.json.
//
//   flutter test tool/make_material_variants.dart
//
// A variant names its parent and keeps only what it changes: the coral trim,
// the dark deck and the polished floors are the same panel, so a change to
// arena_panel.material.json — in the editor's Material window — shows on all
// of them, each keeping its own difference. (The temple of the earlier
// showcase, showcase_3d_old, keeps its temple_stone materials.)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

const _folder = 'assets/materials';
const _panel = '$_folder/arena_panel.material.json';
const _coral = '$_folder/arena_panel_coral.material.json';
const _dark = '$_folder/arena_panel_dark.material.json';
const _polished = '$_folder/arena_panel_polished.material.json';
const _scene = 'assets/scenes/showcase_3d.scene.json';

/// Which pieces of the arena are drawn with which panel.
const _pieces = {
  // The panel itself: walls, steps, pads, pedestals, the tower's frame.
  'Wall north': _panel,
  'Wall south': _panel,
  'Wall east': _panel,
  'Wall west': _panel,
  'Ring steps': _panel,
  'Dummy 1': _panel,
  'Dummy 2': _panel,
  'Tower steps': _panel,
  'Tower rib 1': _panel,
  'Tower rib 2': _panel,
  'Tower rib 3': _panel,
  'Tower rib 4': _panel,
  'Tower rib 5': _panel,
  'Tower rib 6': _panel,
  'Tower cap': _panel,
  'Pad 1': _panel,
  'Pad 2': _panel,
  'Pad 3': _panel,
  'Pad 4': _panel,
  'Pad 5': _panel,
  'Gallery wall': _panel,
  'Pedestal 1': _panel,
  'Pedestal 2': _panel,
  'Pedestal 3': _panel,
  'Pedestal 4': _panel,
  'Pedestal 5': _panel,
  'Pedestal 6': _panel,
  'Pedestal 7': _panel,
  // Coral: the ring's apron and posts.
  'Ring apron': _coral,
  'Ring post 1': _coral,
  'Ring post 2': _coral,
  'Ring post 3': _coral,
  'Ring post 4': _coral,
  // Dark: the deck underfoot, the ring's base, the columns.
  'Deck floor': _dark,
  'Ring base': _dark,
  'High deck column': _dark,
  'Lookout deck column': _dark,
  'Gallery wall panel': _dark,
  // Polished: the floors that shine.
  'Ring mat': _polished,
  'Tower plinth': _polished,
  'High deck': _polished,
  'Lookout deck': _polished,
};

void main() => test('makes the arena panel and its variants', () {
  void write(String path, Material3DFile file) => File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(file.encode());

  // White composite panel, a satin finish.
  write(_panel, const Material3DFile(color: 0xFFE6E9EE, metallic: 0.1, roughness: 0.35));
  // The player's coral, glossier.
  write(
    _coral,
    const Material3DFile(
      parent: _panel,
      color: 0xFFF5746F,
      roughness: 0.3,
      overrides: {'color', 'roughness'},
    ),
  );
  // Charcoal deck plate: darker, duller.
  write(
    _dark,
    const Material3DFile(
      parent: _panel,
      color: 0xFF232A38,
      roughness: 0.55,
      overrides: {'color', 'roughness'},
    ),
  );
  // Polished to a mirror.
  write(
    _polished,
    const Material3DFile(
      parent: _panel,
      color: 0xFFF4F6F8,
      roughness: 0.08,
      overrides: {'color', 'roughness'},
    ),
  );

  final file = File(_scene);
  final scene = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final seen = <String>{};
  for (final entity in (scene['entities'] as List).cast<Map>()) {
    final material = _pieces[entity['name']];
    if (material == null) continue;
    for (final c in (entity['components'] as List).cast<Map>()) {
      final fields = c['fields'];
      // A shape: it has a look (a file saved before shapes took a material
      // file has no `material` yet).
      if (fields is Map && fields.containsKey('roughness')) {
        fields['material'] = material;
        seen.add(entity['name'] as String);
      }
    }
  }
  expect(seen, _pieces.keys.toSet(), reason: 'every piece found');
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(scene)}\n',
  );
});
