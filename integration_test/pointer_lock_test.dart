// Pointer lock in the game and in the editor's play-test, with real mouse
// and keyboard input injected through SendInput (raw input and the window
// see it as the hardware's). Windows only:
//   flutter test integration_test/pointer_lock_test.dart -d windows
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine_editor/just_game_engine_editor.dart';
import 'package:just_third_person_template/editor/editor_wiring.dart';
import 'package:just_third_person_template/game/third_person_game.dart';
import 'package:just_third_person_template/main.dart';
import 'package:just_third_person_template/main_editor.dart';

final class MouseInput extends Struct {
  @Int32()
  external int dx;
  @Int32()
  external int dy;
  @Uint32()
  external int mouseData;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @IntPtr()
  external int dwExtraInfo;
}

final class Input extends Struct {
  @Uint32()
  external int type;
  external MouseInput mi;
}

final class KeyInput extends Struct {
  @Uint16()
  external int wVk;
  @Uint16()
  external int wScan;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int time;
  @IntPtr()
  external int dwExtraInfo;
  @Uint64()
  external int pad; // the union is as big as MOUSEINPUT
}

final class KeyboardInput extends Struct {
  @Uint32()
  external int type;
  external KeyInput ki;
}

typedef _SendInputC = Uint32 Function(Uint32, Pointer<Void>, Int32);
typedef _SendInputDart = int Function(int, Pointer<Void>, int);

final _sendInput = DynamicLibrary.open('user32.dll')
    .lookupFunction<_SendInputC, _SendInputDart>('SendInput');

int moveMouse(int dx, int dy) {
  final input = calloc<Input>();
  input.ref.type = 0;
  input.ref.mi.dx = dx;
  input.ref.mi.dy = dy;
  input.ref.mi.dwFlags = 0x0001; // MOUSEEVENTF_MOVE
  final sent = _sendInput(1, input.cast(), sizeOf<Input>());
  calloc.free(input);
  return sent;
}

int pressKey(int vk) {
  var sent = 0;
  for (final up in [false, true]) {
    final input = calloc<KeyboardInput>();
    input.ref.type = 1; // INPUT_KEYBOARD
    input.ref.ki.wVk = vk;
    input.ref.ki.dwFlags = up ? 0x0002 : 0; // KEYEVENTF_KEYUP
    sent += _sendInput(1, input.cast(), sizeOf<KeyboardInput>());
    calloc.free(input);
  }
  return sent;
}

Future<void> settle(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<double> look(WidgetTester tester, OrbitFollowComponent orbit) async {
  final before = orbit.yaw;
  for (var i = 0; i < 15; i++) {
    moveMouse(20, 0);
    await settle(tester, 1);
  }
  await settle(tester, 4);
  return orbit.yaw - before;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('in the game: a click holds the mouse, Esc lets go', skip: !Platform.isWindows, (tester) async {
    expect(sizeOf<KeyboardInput>(), sizeOf<Input>());
    final game = (await tester.runAsync(() => ThirdPersonGame.start()))!;
    await tester.pumpWidget(ThirdPersonApp(game: game));
    await settle(tester);
    final lock = game.engine.input.pointerLock;
    final orbit = game.engine.world.query([OrbitFollowComponent]).first.getComponent<OrbitFollowComponent>()!;

    await tester.tapAt(tester.getCenter(find.byType(GameWidget)), kind: PointerDeviceKind.mouse);
    await settle(tester);
    final turned = await look(tester, orbit);
    // ignore: avoid_print
    print('POINTER LOCK game: locked=${lock.isLocked} turned=${turned.toStringAsFixed(3)}');
    expect(lock.isLocked, isTrue);
    expect(turned, greaterThan(0.3));

    final keys = pressKey(0x1B); // VK_ESCAPE
    await settle(tester);
    // ignore: avoid_print
    print('POINTER LOCK game: esc sent=$keys locked=${lock.isLocked} requested=${lock.isRequested}');
    expect(lock.isRequested, isFalse);
    expect(lock.isLocked, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(game.dispose);
  });

  testWidgets('in the editor: Play, a click holds the mouse, Pause lets go', skip: !Platform.isWindows, (tester) async {
    final game = (await tester.runAsync(() => ThirdPersonGame.start(level: null, run: false)))!;
    final engine = game.engine;
    final plugin = (await tester.runAsync(
      () => JustGameEditorPlugin.register(engine: engine, modules: EditorWiring.modules()),
    ))!;
    engine.start();
    await tester.pumpWidget(EditorApp(engine: engine, plugin: plugin));
    await settle(tester);
    await tester.runAsync(() => plugin.openScene('level_01'));
    await settle(tester);
    final lock = engine.input.pointerLock;

    plugin.play();
    await settle(tester);
    final orbit = engine.world.query([OrbitFollowComponent]).first.getComponent<OrbitFollowComponent>()!;
    await tester.tapAt(tester.getCenter(find.byType(GameWidget)), kind: PointerDeviceKind.mouse);
    await settle(tester);
    final turned = await look(tester, orbit);
    // ignore: avoid_print
    print('POINTER LOCK editor: locked=${lock.isLocked} turned=${turned.toStringAsFixed(3)}');
    expect(lock.isLocked, isTrue);
    expect(turned, greaterThan(0.3));

    plugin.pause();
    await settle(tester);
    // ignore: avoid_print
    print('POINTER LOCK editor: after pause locked=${lock.isLocked}');
    expect(lock.isLocked, isFalse);

    plugin.stop();
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    plugin.dispose();
    await tester.runAsync(game.dispose);
  });
}
