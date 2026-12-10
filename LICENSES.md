# Licences of the template's assets

Every asset in `assets/` but the player is made by this template's own tools and is dedicated to the public domain (CC0 1.0):

- `assets/models/*.glb` but `player.glb` — written by `tool/make_models.dart`: boxes, a sphere and a cylinder made in code.
- `assets/scenes/`, `assets/animators/` — written by `tool/make_level.dart`; the NPCs' and enemies' graphs, prefabs and colours (`assets/animators/npc.animator.json`, `enemy.animator.json`, `assets/prefabs/npc.prefab.json`, `enemy.prefab.json`, `assets/materials/npc_teal.material.json`, `enemy_charcoal.material.json`, `enemy_coral.material.json`) by `tool/add_characters.dart`. The NPCs and enemies are drawn with `player.glb` (below).
- `assets/input/game.input.json` — the controls, made for this template.

`assets/models/player.glb` is the engine's default character: Adobe Mixamo's X Bot and twenty-two Mixamo animations, reshaped (a broader, masculine build, oval ear disks), coloured in the Just Game Engine palette, renamed (bones and clips) and prepared for the game in Blender by `Assets/jge_default/_tools/` (`build_base.ps1`, then `build_player.ps1`). The game plays every clip it has: idle, walk, run, winded (getting its breath back after a sprint), the guard (`combat_idle`) and its bounce (`combat_bounce`), dejected (after a respawn), five punches (jab, cross, hook, downward elbow, horizontal elbow), five kicks (high, left high, low, body, head), two jumps taken in turn (each cut into take-off, rise, fall and landing), a flinch from a blow (`hit`), two dodges (`dodge`, a duck and weave, and `dodge_back`, a hop back, in place), and `hand_raise`, a wave made for it in Blender. `assets/models/player.combos.json`, its strikes' timing, is measured on it. Mixamo characters and animations are used under Adobe's Mixamo terms: royalty-free in projects such as games, but not to be redistributed on their own.

The player is not covered by the CC0 dedication above.

The packages the game uses carry their own licences; `just_jolt` includes Jolt Physics and joltc (both MIT).
