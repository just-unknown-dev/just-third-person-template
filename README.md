# Third-person template

A third-person 3D game on `just_game_engine`: run, jump and collect coins across steps, a moving lift and an island. Behind the start is a garden of 3D shapes — a ramp, stairs, an arch, a pillar, a hexagon to stand on, a cube to push and a ball to roll — each with a collider matching its shape. East of the ground is a corner built with the world builder kit: a hut of grid tiles, lamp posts (a prefab file) and a platform riding a route. Two NPCs wander near the start, and three enemies wait ahead on the left.

- **3D drawing**: the engine's 3D graphics (`EngineConfig(services: [Graphics3D()])`), drawn by `just_graphics_engine` on Flutter GPU (models, lights, sky, fog, shadows).
- **3D physics**: the engine's own (`package:just_game_engine/just_game_engine_3d.dart`, `EngineConfig(services: [Physics3D()])`) on Jolt: the player is a character that climbs steps and slopes and rides the lift. Jolt is compiled into the game because `pubspec.yaml` asks (`hooks: user_defines: just_jolt: build: true`); a 2D game leaves that out and carries no 3D at all.
- **3D shapes**: the engine's `Cube3DComponent`, `Ramp3DComponent`, `Stairs3DComponent`, `Arch3DComponent`, `Polygon3DComponent` and the rest (`package:just_game_engine/just_game_engine_3d.dart`, drawn by `just_graphics_engine`), each with its own material, and `Collider3DComponent(shape: Collider3DShape.matchShape)` (the engine's 3D physics) to make them solid. In the editor, right-click the ground: under *Add*, *Shapes…*, *Solid shapes…* and *Trigger shapes…*.
- **Materials**: the showcase training arena (`showcase_3d`) is one panel and its variants — coral trim, the dark deck, polished floors — each keeping only what it changes (`assets/materials/arena_panel*.material.json`, made by `flutter test tool/make_material_variants.dart`). Change the panel in the editor's **Material window** and every variant follows. The earlier temple showcase is kept as `showcase_3d_old`, with its stone materials.
- **Day and night**: the arena's day turns over (`DayNightCycle3DComponent` on its Sky, from `lib/game/game_components.dart`): the sun crosses the sky and sets, a dim moon lights the night, the sky, its light, the fog and the exposure follow the time of day, and the lamps brighten after dark. `Spin3DComponent` turns the gallery's exhibits. They are the game's own components, taught to the engine by `GameComponents.extension` in `ThirdPersonGame.extensions`, so the editor shows and saves them like any other. A material dropped on a shape or a model in the viewport draws it.
- **World building**: `just_world_builder_kit`: terrain (`Terrain3DComponent`), scatter (`Scatter3DComponent`), splines (`SplineSweep3DComponent`; the route's `PathFollower3DComponent`) and grid tiles (the hut's `GridTiles3DComponent` from `assets/tiles/blocks.meshlib.json`), each solid through a matching collider. In the editor it is **World Builder** in the Level Designer's switch: Block, Floor, Ramp, Spline, Tiles, Terrain and Scatter.
- **Gameplay**: `just_third_person_kit`: camera-relative movement with coyote time and a buffered jump, crouching, punch and kick combos (`ThirdPersonCombatComponent`: a press in a strike's window chains the next, and `StrikeHit3DEvent` says when each blow lands, for a game to apply damage), an orbit camera that stays out of walls, coins, the lift, a checkpoint.
- **NPCs and enemies** (`lib/game/game_characters.dart`): the player's own model (`assets/models/player.glb`) in other colours, as prefabs (`assets/prefabs/npc.prefab.json`, `enemy.prefab.json`) whose model draws its own materials over the player's coral and light grey (`ModelComponent.materials`: `assets/materials/npc_teal.material.json`, `enemy_charcoal.material.json`, `enemy_coral.material.json`). Two teal NPCs wander near where they stand (left of the start, and behind it past the arch) and stop to turn and wave when the player comes near (`Npc3DComponent`). Three charcoal enemies with coral joints wait in their guard ahead on the left; in sight they run at the player and throw chains of its own punches and kicks (`assets/models/player.combos.json`), and go back when led too far (`Enemy3DComponent`). Their blows that come home make the player flinch; they dodge some of the player's strikes (a duck and weave, or a hop back); the player's blows make them flinch, and the third in quick succession — or a chain's last strike — knocks them down as ragdolls, and they get up again (`KnockDown3DComponent`). `flutter test tool/add_characters.dart` writes their colours, graphs (`assets/animators/npc.animator.json`, `enemy.animator.json`) and prefabs, and puts them in level_01.
- **Dodging and taking blows** (`lib/game/game_fighting.dart`): the dodge button ducks and weaves on the spot; with the stick pulled back, away from where the player faces, it hops back 2.3 m. An enemy's blow misses a dodging player; one that lands makes it flinch — pushed back a little, turned to who hit it, its strike cut short, unable to move or strike until it recovers (`PlayerDefense3DSystem`, `PlayerHurt3DEvent`). Both end in the guard. The hop back's clip is in place: the build took its travel out, and the game moves the player by the same curve (`FightMoves.hopBack`).
- **Skeletons** (the engine's, with **Rig Studio**, `just_rig_editor`): a dummy, the CC0 mannequin (`tool/make_models.dart`), plays the player's idle retargeted onto its own bones as it loads (`assets/animators/dummy.animator.json` names `assets/models/player.glb#idle`); `flutter test tool/add_skeleton_demo.dart` puts one in the level. A punch or kick that lands near an enemy staggers it, and its third in quick succession (or a chain's last) knocks it down — its `Ragdoll3DComponent` goes limp, pushed away — and it gets up again (`KnockDown3DComponent`, in `lib/game/game_components.dart`). The player places its feet on what is under them (`FootPlacement3DComponent`), turns its head to the dummy when there is one (`LookAt3DComponent`), and waves near it through its right arm alone (the animator's *Wave* layer, masked by `assets/masks/right_arm.bonemask.json`).
- **3D sound** (`just_audio_engine`, through the engine's audio components): heard from the player, facing like the camera (`AudioListenerComponent(faceCamera: true)` on the Player). The orb hums, the lift drones (with doppler as it passes), each coin sparkles until taken; far sounds fade and are muffled. Wind and music are heard the same everywhere. `GameAudioSystem` makes the play's sounds where they happen: footsteps, jumps, landings, coins, the checkpoint, a respawn, crates and the ball knocking into things. Every sound is made by `tool/make_sounds.dart`. In the editor, a selected 3-D sound shows how far it carries; sound plays only in a play-test.
- **Mouse look**: a click holds the mouse in the window on Windows (`engine.input.lockPointerOnClick`, from `just_inputs`), in the game and in the editor's play-test; Esc lets it go, as do Pause and Stop in the editor.

## Controls

| | Keyboard and mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD or arrows | left stick, d-pad | left stick |
| Look | mouse (click first) | right stick | right stick |
| Jump | Space | A / Cross | JUMP |
| Run | Left Shift | left stick press | RUN |
| Crouch | C or Left Ctrl | right stick press | CROUCH |
| Punch (again in time: a combo) | J, left click | X / Square | PUNCH |
| Kick (again in time: a combo) | K, right click | Y / Triangle | KICK |
| Dodge (stick pulled back: hop back) | L | B / Circle | DODGE |
| Zoom | R / F, wheel | shoulders | |

## Run

```
flutter run -d windows                              # the game
flutter run -d <android device>
flutter run -t lib/main_editor.dart -d windows      # the game with the editor
```

With the `just` tool (just_core_cli, pinned in `dev_dependencies`, with the game commands from just_game_engine_cli; `ju` is the same tool): `just game run`, `just game run --editor`, `just game build windows` (a release build, checked to hold no editor) and `just check`.

Flutter GPU is switched on in each runner (`windows/runner/main.cpp`, `linux/runner/my_application.cc`, the Android manifest, the iOS and macOS `Info.plist`s). Where it can't run — the web for now, a phone without Vulkan — the game shows why instead of a blank screen.

## The editor

`lib/main_editor.dart` is the authoring entry point: the game with `just_game_engine_editor` over it, desktop only (it saves the project's own files; on a phone or the web it says so and offers the game). It boots the engine exactly as the game does (`ThirdPersonGame.start`, with no level and not started yet) and opens with no scene: open `level_01` from the start card or the Scenes panel; after that it reopens the last scene by itself. **F1** hides and shows it.

Its modules come from the installed Asset Store items (see below): the kit's pieces as prefabs in the viewport menu (`ThirdPersonModule`). The Asset Store window is the editor's own. The 3D side of the editor is the editor's own, there for any project with 3D graphics or physics: models in the Assets dock, picking, light and camera aids and inspectors (with a `Graphics3D` in `EngineConfig.services`), and the 3D bodies and colliders — outlines, checks, Solid and Trigger shapes (with 3D physics).

A hot reload (**r**) runs `lib/editor/editor_wiring.dart` again: an extension or a system added to `ThirdPersonGame` since launch, and the modules as the code now makes them. A hot restart (**R**) for the rest.

## The editor never ships

- `lib/main.dart` never imports the editor (`test/release_imports_test.dart` walks its imports; the banned list is the editor's packages plus what each store item's `just_store.json` marks editor-only).
- `lib/main_editor.dart` is the game in a profile or release build: its `main` is one constant `if (kDebugMode)`, so the compiler drops the editor branch (`test/main_editor_release_gate_test.dart` keeps it that shape).
- The editor packages are dev dependencies, so a release build leaves out the native plugins only they bring.
- Right after a release build, check the build itself (both entry points must pass; the platforms are windows, linux, macos and web):

  ```
  flutter build windows --release
  dart run tool/check_release_build.dart --platform windows

  flutter build windows --release -t lib/main_editor.dart
  dart run tool/check_release_build.dart --platform windows
  ```

  `dart run tool/check_release_imports.dart` is the fast import walk on its own.

## The Asset Store

The shop button under the editor's transform tools (top right of the viewport), or Ctrl+Shift+G, opens the Asset Store, which is part of the editor; `just store ...` is the same store in a terminal. Each item is a Dart package, recorded in `just_store.lock.json`. In this template the first-party packages are **linked** items (checkouts found through `pubspec_overrides.yaml`, listed but never moved or updated): the editor, the store's core (`just_asset_store`), `just_world_builder_kit` and `just_third_person_kit`.

Items register themselves through two generated files — never edit them:

- `lib/game/store_extensions.g.dart`: what the items teach the engine (`ThirdPersonKit.extension`). `ThirdPersonGame.extensions` spreads it; the game's own go after it.
- `lib/editor/store_modules.g.dart`: the items' editor modules, which `EditorWiring.modules` spreads.

After changing the lockfile by hand, write them again (`test/store_registry_test.dart` fails while they are stale):

```
dart run just_asset_store:just_plugin store generate     # or: just store generate
```

## Where things are

| | |
|---|---|
| `lib/main.dart` | the app: starts the game, shows it or the fallback screen |
| `lib/main_editor.dart` | the editor over the game (debug builds; the game otherwise) |
| `lib/editor/editor_wiring.dart` | the editor's modules, wired again after each hot reload |
| `lib/editor/store_modules.g.dart` | the store items' editor modules (generated) |
| `lib/game/third_person_game.dart` | the engine set up for 3D, its systems, the level loaded, coins counted |
| `lib/game/store_extensions.g.dart` | the store items' engine extensions (generated) |
| `lib/game/game_view.dart` | the view, the coin count, the mouse lock, the fallback screen |
| `lib/game/game_components.dart` | the game's own components: the day turning over (`DayNightCycle3DComponent`), the spinning exhibits (`Spin3DComponent`), taught to the engine by `GameComponents.extension` |
| `lib/game/game_characters.dart` | the NPCs and enemies: wandering and waving (`Npc3DComponent`), chasing, striking, dodging and flinching (`Enemy3DComponent`) |
| `lib/game/game_fighting.dart` | dodging and taking blows: the moves (`FightMoves`), an enemy's blow (`EnemyBlow3DEvent`), the player's dodges and flinches (`PlayerDefense3DSystem`) |
| `lib/game/game_audio.dart` | the play's sounds: steps, jumps, landings, coins, the checkpoint, a respawn, knocks |
| `just_store.lock.json` | the Asset Store's items, and where they are |
| `just.json` | what `just` knows about the project: its title and package set |
| `tool/check_release_*.dart` | the release checks |
| `assets/scenes/level_01.scene.json` | the level (first written by `tool/make_level.dart`, since shaped in the editor: running the tool again starts it over) |
| `assets/terrain/level_01/` | the terrain's heights and layers (`.jterrain`, written as the scene is saved) |
| `assets/tiles/` | the grid tiles' mesh library |
| `assets/prefabs/` | prefab files: the lamp post, the NPC and the enemy |
| `assets/animators/player.animator.json` | the player's states, playing every clip it has: idle, walk and run blended by speed; the walk slowed while crouching; a jump, one of its two in turn: its take-off (the wind-up), rise, fall and landing; winded, standing after a sprint, and dejected, put back after a fall (`PlayerMood3DSystem`); each strike of its two five-strike chains, and the guard after, settling into a bounce; a wave on a right-arm layer (written by `tool/make_level.dart`; open it in the editor's **Animator** — *Edit in Animator* in the Assets dock — to see it as a graph, and the state the player is in while you play) |
| `assets/input/game.input.json` | the controls |
| `assets/models/` | the models (written by `tool/make_models.dart`), and the player: the engine's default character (`player.glb`, built in Blender by `Assets/jge_default/_tools/` and copied in), with its strikes' timing and chains (`player.combos.json`). The game plays every clip it has: it walks, runs, crouches with its walk, jumps (two jumps in turn, each with a take-off, rise, fall and landing), gets its breath back after a sprint, hangs its head after a fall, punches and kicks in five-strike chains, bounces in its guard, dodges (a duck and weave, a hop back), flinches from a blow and waves |
| `assets/audio/` | the sounds, mono for 3D and stereo for the wind and music (written by `tool/make_sounds.dart`) |

Make the assets again after changing the tools:

```
dart run tool/make_models.dart
dart run tool/make_sounds.dart
flutter test tool/make_level.dart                                   # the level (starting it over) and the animator graph
flutter test tool/make_level.dart --plain-name "animator graph"     # the animator graph alone
```

## Tests

```
flutter test --concurrency=2                  # headless: boots on Jolt, walks, takes a coin;
                                              # the world builder corner: tiles, lamps, the route; the NPCs and enemies;
                                              # dodging and taking blows;
                                              # the level's sounds and the play's;
                                              # the editor wiring, the release checks, the store files
flutter test integration_test -d windows      # a real window: walks for 3 s, saves build/walk.png;
                                              # looks back at the shapes, saves build/shapes.png
```

## Platforms

Windows and Android are tested. On a Pixel 8 (Impeller on Vulkan) the release build runs at about 110-120 FPS, walks on the touch stick, and keeps its state across going to the background. iOS, macOS and Linux build from the same code but have not been tried. The web shows the fallback screen.

On a touch screen the game draws its controls (`OnScreenControls`): the left stick moves, the right stick looks, with JUMP, RUN, CROUCH, PUNCH, KICK and DODGE buttons; where they sit is the controls' `onScreen` list.
