// Proves the editor cannot reach a release build.
//
// Walks every import/export/part from lib/main.dart, resolving package: URIs
// through .dart_tool/package_config.json, and fails if the graph reaches the
// editor, a kit's design-time library, an editor tool, or the app's own
// editor modules (lib/editor/). A grep of the compiled output is the ground
// truth; this is the fast version that runs in tests and before a build.
//
//   dart run tool/check_release_imports.dart [entry] [--root <project dir>]
//
// The walk and the rules are the `just` tool's (`just game check
// release-imports`, from just_game_engine_cli): what must not ship is the editor's own packages plus
// what each installed store item's just_store.json says is editor-only, so
// installing an editor tool guards it with no edit here. A walk that could
// not look everywhere (no entry point, packages never fetched, an import of
// a file that isn't there) proves nothing, so it fails too, saying why.

import 'dart:io';

import 'package:just_game_engine_cli/just_game_engine_cli.dart';

/// What must not be reachable, as package names or `package/path`
/// prefixes: the editor's own packages and every installed store item's
/// editor-only libraries.
List<String> storeForbidden(Directory root) =>
    JustProject(root.path).releaseRules().forbidden;

/// Every forbidden file reachable from [entry], with the path that reached
/// it.
List<String> findForbiddenImports(File entry, {Directory? root}) {
  final project = JustProject((root ?? Directory.current).path);
  final relative =
      project.relativeOf(entry.absolute.path) ??
      entry.path.replaceAll(r'\', '/');
  return project.editorReachableFrom(relative);
}

void main(List<String> args) {
  var entry = 'lib/main.dart';
  Directory? root;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--root') {
      root = Directory(args[++i]);
    } else {
      entry = args[i];
    }
  }
  final entryFile = File(root == null ? entry : '${root.path}/$entry');
  final List<String> offenders;
  try {
    offenders = findForbiddenImports(entryFile, root: root);
  } on ReleaseImportsUnchecked catch (e) {
    stderr.writeln(e.message);
    if (e.reachable.isNotEmpty) {
      stderr.writeln('Editor code it reached on the way:');
      for (final o in e.reachable) {
        stderr.writeln('  $o');
      }
    }
    exitCode = 1;
    return;
  }
  if (offenders.isEmpty) {
    stdout.writeln(
      'OK: nothing from ${storeForbidden(root ?? Directory.current)} or '
      '${ReleaseRules.appEditorFolder} is reachable from $entry',
    );
    return;
  }
  stderr.writeln('Editor code is reachable from $entry:');
  for (final o in offenders) {
    stderr.writeln('  $o');
  }
  exitCode = 1;
}
