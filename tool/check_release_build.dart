// Proves a release build holds no editor: the ground truth that
// check_release_imports.dart stands in for while tests run.
//
// Run it right after a release build, before anything else touches the
// build folder or the generated plugin lists (a debug build or `pub get`
// rewrites those) — or let `just game build windows` build and check in one go:
//
//   flutter build windows --release
//   dart run tool/check_release_build.dart --platform windows
//
//   flutter build windows --release -t lib/main_editor.dart
//   dart run tool/check_release_build.dart --platform windows
//
// Both entry points must pass: lib/main.dart never imports the editor, and
// lib/main_editor.dart is the game outside a debug build. The platforms are
// windows, linux, macos and web.
//
// The check is the `just` tool's (`just game check release-build`): the compiled
// Dart for names only the editor has — its own, and every installed store
// item's editor modules, from their just_store.json — and the native plugins
// the build linked for those only the dev dependencies bring.

import 'dart:io';

import 'package:just_game_engine_cli/just_game_engine_cli.dart';

final JustProject _here = JustProject(Directory.current.path);
final ReleaseRules _rules = _here.releaseRules();

/// Class names only the editor and its modules have.
List<String> get editorClassNames => _rules.classNames;

/// String literals only the editor and its modules have; these survive
/// even a minified web build.
List<String> get editorStrings => _rules.strings;

/// In every build of this game (lib/main.dart's title): a build without it
/// is not this app's, or is not what this tool can read.
String get gameMarker => _rules.gameMarker!;

/// The platforms a build can be checked for.
const platforms = ReleaseBuild.platforms;

/// The editor's names found in compiled Dart [code] — the build's bytes read
/// as Latin-1. With [classNames] false (the web) only string literals count.
List<String> editorMarkersIn(String code, {required bool classNames}) =>
    ReleaseBuild.markersIn(code, _rules, classNames: classNames);

/// Whether an AOT snapshot looks obfuscated: a class name every Flutter app
/// has is not in it.
bool looksObfuscated(String code) =>
    !code.contains(ReleaseBuild.frameworkClassName);

/// The native plugins for [platform] that only dev dependencies bring.
Set<String> devOnlyPlugins(Directory root, String platform) =>
    JustProject(root.path).devOnlyPlugins(platform);

/// The plugins a CMake build links, from its generated plugin list.
Set<String> linkedPlugins(String cmake) => ReleaseBuild.linkedPlugins(cmake);

/// Checks [platform]'s release build under [root], against this game.
ReleaseReport checkReleaseBuild(Directory root, String platform) =>
    JustProject(root.path).checkReleaseBuild(platform, rules: _rules);

void main(List<String> args) {
  final i = args.indexOf('--platform');
  final platform = i >= 0 && i + 1 < args.length
      ? args[i + 1]
      : Platform.operatingSystem;
  if (!platforms.contains(platform)) {
    stderr.writeln(
      'Usage: dart run tool/check_release_build.dart '
      '[--platform ${platforms.join('|')}]',
    );
    exitCode = 64;
    return;
  }
  final report = checkReleaseBuild(Directory.current, platform);
  for (final n in report.notes) {
    stdout.writeln('  $n');
  }
  for (final w in report.warnings) {
    stdout.writeln('! $w');
  }
  for (final e in report.errors) {
    stderr.writeln('x $e');
  }
  stdout.writeln(
    report.ok
        ? 'OK: the $platform release build holds no editor.'
        : 'FAILED: see above.',
  );
  if (!report.ok) exitCode = 1;
}
