# Tavern Duel

Godot card-battle prototype based on the `godot-child` particle optimization candidate from 2026-11-06. It is not a claim of improved whole-game FPS or Android stability.

## Build APK

Run **Actions → Android candidate APK → Run workflow**. The artifact contains the APK, SHA256 and validation report. Godot 4.7.1, ARM64, Android 7+.

The CI build uses a fresh disposable debug signing key on every run. New test builds use a run-specific package ID (`org.dot.tavernduel.childcandidate.ciN`) and label so they install alongside earlier tests rather than overwriting their data. Existing CI1-CI4 builds shared a package ID and cannot update one another because their signatures differ. Do not uninstall an existing app with data you need. No persistent signing key is stored in this repository.

## Source and scope

The original snapshot came from `godot-child/TavernDuel`; subsequent commits fix packaging, mobile interaction and presentation bugs. Focused headless regressions run in CI, but do not replace Android device testing.

Git LFS is not required for this initial snapshot: largest file is below GitHub's 100 MiB per-file limit (about 27.9 MB), and the total source is about 580 MB. APKs, build output and imported Godot cache are excluded. Using regular Git avoids additional LFS bandwidth/storage quotas for Actions; reconsider LFS if large binary histories grow.

Third-party game artwork/audio retain their respective owners' rights. Keep private; no public distribution license is granted. Personal, non-commercial fan prototype.

## Godot 开发入口

直接打开 `project.godot`，运行 `main.tscn`。主场景现在实例化 `scenes/presentation/match_presentation.tscn`，不再由 `game.gd` 临时创建整套表现层。节点引用通过 Inspector 绑定；脚本实例化测试也复用同一套场景。

| 要修改的内容 | 编辑入口 |
| --- | --- |
| 主场景组合、画布、棋盘显示、光标、字体、服务节点 | `scenes/presentation/match_presentation.tscn` |
| 桌面棋盘几何、节点 Transform、材质、相机、灯光 | `scenes/board/desktop_board.tscn` |
| 手机棋盘几何、节点 Transform、材质、灯光 | `scenes/board/phone_board.tscn` |
| 棋盘变体选择、棋盘控制器 | `scenes/board/board_controller.tscn`，以及 OriginalBoard 的 `board_scene` 属性 |
| 手机英雄、随从区域、牌库、法力区、碰撞/视觉边界 | `resources/layout/phone_board_layout.tres`，在 SourcePhoneLayout 的 `layout_resource` 属性中替换 |
| 手机相机、视场角、裁剪面、不同宽高比的位置 | `resources/layout/phone_camera.tres`，在 SourcePhoneLayout 的 `camera_profile` 属性中替换 |
| 手机放牌/瞄准射线碰撞区域 | `resources/layout/phone_input_hitboxes.tres` |
| 3D 表现相机、环境和补光 | `scenes/presentation/spatial_rig.tscn` |
| 随从实例根和 Projection | `scenes/actors/minion_actor.tscn` |
| 回合、战斗、死亡、瞄准等表现控制器组合 | `scenes/presentation/match_effects.tscn` |
| 回合音频节点、音量和总线 | `scenes/presentation/flow_audio.tscn` |
| 加载失败界面 | `scenes/ui/loading_error.tscn` |

手机相机以 `camera_profile` 为唯一权威：棋盘渲染与输入投影共享同一个资源，保证宽高比变化、震屏后仍能准确命中。不要单独调整手机棋盘中的 Camera3D 来改变视角。`LayoutAnchors` 中的 Marker2D 用于兼容布局；启用原生手机投影后，应编辑 `phone_board_layout.tres`。

静态棋盘的节点、网格、材质已保存为 `.tscn` / `.tres` / `.res`，运行时直接实例化。布局和输入碰撞参数是类型化的 `Transform3D`、`AABB`、`Vector3` 等 Godot 属性。网格可共享，动态材质按场景实例隔离；运行时不会重新用来源 JSON 覆盖静态节点的编辑。

`game.gd` 仍负责现有对局状态、输入协调和部分自定义绘制；规则在 `dual_class_rules.gd`，对局流程在 `classic_match_flow.gd`，表现组合在 `match_presentation.gd`。复杂卡面、多通道材质、粒子和旧动画播放器仍保留来源数据兼容层，尚未全部改成 AnimationPlayer/GPUParticles3D 场景。JSON 本身可以继续用于内容和来源记录；新的静态布局应在场景/资源中编辑。

`tools/import_board_scenes.gd`、`tools/migrate_board_layout.py`、`tools/migrate_phone_input_hitboxes.py` 是一次性离线迁移工具，正常开发和运行不需要执行。重新执行会覆盖导入结果，已经人工调整过的场景和资源应先另存；来源 JSON 保留用于等价性回归。

验证场景迁移（把 `godot` 替换为本机引擎路径）：

```sh
godot --headless --path . --script res://tests/match_scene_composition_test.gd
godot --headless --path . --script res://tests/native_board_scene_test.gd
godot --headless --path . --script res://tests/board_layout_resource_test.gd
godot --headless --path . --script res://tests/board_camera_profile_integration_test.gd
godot --headless --path . --script res://tests/spatial_scene_composition_test.gd
godot --path . --rendering-method gl_compatibility --script res://tests/match_graphical_smoke.gd -- build/scene-smoke.png --practice
```

图形 smoke 可附加 `--phone` 验证手机场景分支；这不能替代 Android 真机测试。
