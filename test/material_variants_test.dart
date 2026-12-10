// The showcase arena is one panel and its variants: every piece names a
// material the game ships, each variant resolves over its parent, and a
// change to the parent reaches every variant that does not change it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

Material3DFile? _read(String path) {
  final f = File(path);
  return f.existsSync() ? Material3DFile.parse(f.readAsStringSync()) : null;
}

void main() {
  test("the arena's pieces are drawn with the panel and its variants", () {
    final scene =
        jsonDecode(
              File('assets/scenes/showcase_3d.scene.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final used = <String>{};
    for (final e in (scene['entities'] as List).cast<Map>()) {
      for (final c in (e['components'] as List).cast<Map>()) {
        final m = (c['fields'] as Map)['material'];
        if (m is String && m.isNotEmpty) used.add(m);
      }
    }
    expect(used, {
      'assets/materials/arena_panel.material.json',
      'assets/materials/arena_panel_coral.material.json',
      'assets/materials/arena_panel_dark.material.json',
      'assets/materials/arena_panel_polished.material.json',
    });
    for (final path in used) {
      final resolved = MaterialChain.resolve3D(path, _read);
      expect(resolved.problems, isEmpty, reason: path);
      expect(resolved.value.validate(), isEmpty, reason: path);
    }
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- assets/materials/'),
    );
  });

  test('a variant keeps only its difference', () {
    const base = 'assets/materials/arena_panel.material.json';
    final dark = _read('assets/materials/arena_panel_dark.material.json')!;
    expect(dark.parent, base);
    expect(dark.overrides, {'color', 'roughness'});
    // The parent made metallic: the variant follows, its own values kept.
    final metal = _read(base)!.copyWith(metallic: 0.6);
    final shown = dark.resolve(metal);
    expect(shown.metallic, 0.6);
    expect(shown.roughness, dark.roughness);
  });
}
