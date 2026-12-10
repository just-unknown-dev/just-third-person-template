// Writes the game's models into assets/models/: simple shapes made in code,
// so the template carries no binary file nobody can make again (see
// LICENSES.md). All but the player: player.glb is the engine's default
// character, built in Blender (Assets/jge_default/_tools/build_base.ps1,
// then build_player.ps1) and copied in with player.combos.json, its strikes'
// timing; this leaves them alone.
//
//   dart run tool/make_models.dart
//
// glTF axes: +Y up, metres. The ground's top is at y = 0; every other model
// is centred on its origin, so a collider of the same size needs no offset.
import 'dart:io';
import 'dart:math' as math;

// Pure Dart, so this script runs without Flutter.
import 'package:just_graphics_engine/fixtures.dart';

void main() {
  Directory('assets/models').createSync(recursive: true);
  _write('ground', _box(40, 1, 40, lift: -0.5), _matte(0.34, 0.46, 0.3));
  _write('block', _box(1, 1, 1), _matte(0.62, 0.6, 0.58));
  _write('platform', _box(1, 1, 1), _matte(0.3, 0.52, 0.85));
  _write('crate', _box(1, 1, 1), _matte(0.72, 0.45, 0.2));
  _write('coin', _sphere(0.25, 24, 12), {
    'baseColorFactor': [1.0, 0.78, 0.25, 1.0],
    'metallicFactor': 1.0,
    'roughnessFactor': 0.25,
  }, emissive: [0.4, 0.3, 0.05]);
  _write('flag', _cylinder(0.06, 2, 12), _matte(0.9, 0.9, 0.92));
  // The CC0 mannequin (humanoid bones, a walk and an idle): the dummy.
  File('assets/models/mannequin.glb').writeAsBytesSync(mannequinGlb());
}

Map<String, dynamic> _matte(double r, double g, double b) => {
  'baseColorFactor': [r, g, b, 1.0],
  'metallicFactor': 0.0,
  'roughnessFactor': 0.85,
};

typedef _Mesh = ({List<double> positions, List<double> normals, List<int> indices});

void _write(String name, _Mesh mesh, Map<String, dynamic> pbr, {List<double>? emissive}) {
  final w = GlbWriter();
  final m = w.addMesh([
    {
      'attributes': {
        'POSITION': w.addFloats(mesh.positions, 'VEC3', withBounds: true),
        'NORMAL': w.addFloats(mesh.normals, 'VEC3'),
      },
      'indices': w.addInts(mesh.indices, 'SCALAR', 5123, indices: true),
      'material': w.addMaterial({
        'name': name,
        'pbrMetallicRoughness': pbr,
        'emissiveFactor': ?emissive,
      }),
    },
  ], name: name);
  w.setScene([w.addNode({'name': name, 'mesh': m})]);
  final file = File('assets/models/$name.glb')..writeAsBytesSync(w.toGlb());
  stdout.writeln('${file.path}: ${mesh.indices.length ~/ 3} triangles');
}

/// A box [x] by [y] by [z] about the origin, moved up by [lift].
_Mesh _box(double x, double y, double z, {double lift = 0}) {
  final positions = <double>[], normals = <double>[], indices = <int>[];
  const faces = [
    ([1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]),
    ([-1.0, 0.0, 0.0], [0.0, 0.0, 1.0], [0.0, 1.0, 0.0]),
    ([0.0, 1.0, 0.0], [0.0, 0.0, 1.0], [1.0, 0.0, 0.0]),
    ([0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 1.0]),
    ([0.0, 0.0, 1.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]),
    ([0.0, 0.0, -1.0], [0.0, 1.0, 0.0], [1.0, 0.0, 0.0]),
  ];
  final half = [x / 2, y / 2, z / 2];
  for (final (n, u, v) in faces) {
    final base = positions.length ~/ 3;
    for (final (su, sv) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)]) {
      for (var c = 0; c < 3; c++) {
        positions.add((n[c] + su * u[c] + sv * v[c]) * half[c] + (c == 1 ? lift : 0));
        normals.add(n[c]);
      }
    }
    indices.addAll([base, base + 1, base + 2, base, base + 2, base + 3]);
  }
  return (positions: positions, normals: normals, indices: indices);
}

/// A sphere of [radius] about the origin.
_Mesh _sphere(double radius, int segments, int rings) {
  final positions = <double>[], normals = <double>[], indices = <int>[];
  for (var r = 0; r <= rings; r++) {
    final theta = math.pi * r / rings;
    for (var s = 0; s <= segments; s++) {
      final phi = 2 * math.pi * s / segments;
      final n = [math.sin(theta) * math.sin(phi), math.cos(theta), math.sin(theta) * math.cos(phi)];
      positions.addAll([n[0] * radius, n[1] * radius, n[2] * radius]);
      normals.addAll(n);
    }
  }
  final row = segments + 1;
  for (var r = 0; r < rings; r++) {
    for (var s = 0; s < segments; s++) {
      final a = r * row + s, b = a + row;
      indices.addAll([a, b, a + 1, a + 1, b, b + 1]);
    }
  }
  return (positions: positions, normals: normals, indices: indices);
}

/// A capped cylinder of [radius] and [height] about the origin.
_Mesh _cylinder(double radius, double height, int segments) {
  final positions = <double>[], normals = <double>[], indices = <int>[];
  final lo = -height / 2, hi = height / 2;
  for (var s = 0; s <= segments; s++) {
    final phi = 2 * math.pi * s / segments;
    final nx = math.sin(phi), nz = math.cos(phi);
    positions.addAll([nx * radius, lo, nz * radius, nx * radius, hi, nz * radius]);
    normals.addAll([nx, 0, nz, nx, 0, nz]);
  }
  for (var s = 0; s < segments; s++) {
    final a = s * 2;
    indices.addAll([a, a + 2, a + 1, a + 1, a + 2, a + 3]);
  }
  for (final (y, ny) in [(hi, 1.0), (lo, -1.0)]) {
    final centre = positions.length ~/ 3;
    positions.addAll([0, y, 0]);
    normals.addAll([0, ny, 0]);
    for (var s = 0; s <= segments; s++) {
      final phi = 2 * math.pi * s / segments;
      positions.addAll([math.sin(phi) * radius, y, math.cos(phi) * radius]);
      normals.addAll([0, ny, 0]);
    }
    for (var s = 0; s < segments; s++) {
      final a = centre + 1 + s;
      indices.addAll(ny > 0 ? [centre, a, a + 1] : [centre, a + 1, a]);
    }
  }
  return (positions: positions, normals: normals, indices: indices);
}
