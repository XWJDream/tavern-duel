# Tavern Duel

Godot card-battle prototype based on the `godot-child` particle optimization candidate from 2026-11-06. It is not a claim of improved whole-game FPS or Android stability.

## Build APK

Run **Actions → Android candidate APK → Run workflow**. The artifact contains the APK, SHA256 and validation report. Godot 4.7.1, ARM64. The default Mobile renderer targets Android 9+ devices with Vulkan support.

The CI build uses a fresh disposable debug signing key on every run. New test builds use a run-specific package ID (`org.dot.tavernduel.childcandidate.ciN`) and label so they install alongside earlier tests rather than overwriting their data. Existing CI1-CI4 builds shared a package ID and cannot update one another because their signatures differ. Do not uninstall an existing app with data you need. No persistent signing key is stored in this repository.

## Source and scope

The original snapshot came from `godot-child/TavernDuel`; subsequent commits fix packaging, mobile interaction and presentation bugs. Focused headless regressions run in CI, but do not replace Android device testing.

Git LFS is not required for this initial snapshot: largest file is below GitHub's 100 MiB per-file limit (about 27.9 MB), and the total source is about 580 MB. APKs, build output and imported Godot cache are excluded. Using regular Git avoids additional LFS bandwidth/storage quotas for Actions; reconsider LFS if large binary histories grow.

Third-party game artwork/audio retain their respective owners' rights. Keep private; no public distribution license is granted. Personal, non-commercial fan prototype.

## Godot 开发入口

打开 `project.godot` 后按 F6 可单独运行当前场景，按 F5 验证完整启动。项目入口 `scenes/ui/launch.tscn` 先显示酒馆加载页，再后台读取对局场景 `main.tscn`。对局场景实例化 `scenes/presentation/match_presentation.tscn`，节点引用通过 Inspector 绑定。传入 `-- --startup-timing` 可记录启动阶段耗时。卡面读回校验可用 `-- --card-cache-pixel-audit` 单独开启。

| 要修改的内容 | 编辑入口 |
| --- | --- |
| 主场景组合、画布、棋盘显示、光标、旧绘制字体、服务节点 | `scenes/presentation/match_presentation.tscn` |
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
| 酒馆加载页 | `scenes/ui/startup_splash.tscn` |
| 加载失败界面 | `scenes/ui/loading_error.tscn` |
| 固定 HUD、名字、提示、悬浮信息、字体与样式 | `scenes/ui/match_hud.tscn` 及其 Theme |
| 战场绘制与空间层后置合成 | Presentation 场景中的 `WorldPresentation` / `PostSpatialCanvas`，以及 `scripts/presentation/` 下对应 renderer |
| 输入路由、触摸/鼠标拖动阈值 | `scenes/input/input_router.tscn` |
| 练习/参考卡牌定义、头像索引和 UI 纹理清单 | `resources/cards/classic_catalog.tres`（主场景 `card_catalog`） |
| 手牌、棋盘、战斗历史和结算使用的卡面系列 | `assets/card_art/collection.tres` 的 `edition`，可选 `mixed`（默认）、`claude`、`deepseek`、`gpt` 或 `gemini`，保存后重新运行 |

手机相机以 `camera_profile` 为唯一权威：棋盘渲染与输入投影共享同一个资源，保证宽高比变化、震屏后仍能准确命中。不要单独调整手机棋盘中的 Camera3D 来改变视角。`LayoutAnchors` 中的 Marker2D 用于兼容布局；启用原生手机投影后，应编辑 `phone_board_layout.tres`。

静态棋盘的节点、网格、材质已保存为 `.tscn` / `.tres` / `.res`，运行时只加载当前平台的棋盘。默认路径在 BoardController 的 `desktop_scene_path` / `phone_scene_path` 属性中选择；显式设置 PackedScene 覆盖时，会随控制器预载该自定义资源。布局和输入碰撞参数是类型化的 `Transform3D`、`AABB`、`Vector3` 等 Godot 属性。网格可共享，动态材质按场景实例隔离；运行时不会重新用来源 JSON 覆盖静态节点的编辑。

`game.gd` 仍负责现有对局状态、输入协调、操作提交和部分自定义绘制；规则在 `dual_class_rules.gd`，对局流程在 `classic_match_flow.gd`，AI 选择在 `scripts/match/opponent_policy.gd`，表现组合在 `match_presentation.gd`。AI 决策只返回指令，提交操作继续使用同一套规则和表现入口。复杂卡面、多通道材质、粒子和旧动画播放器仍保留来源数据兼容层，尚未全部改成 AnimationPlayer/GPUParticles3D 场景。JSON 本身可以继续用于内容和来源记录；新的静态布局应在场景/资源中编辑。

`tools/import_board_scenes.gd`、`tools/migrate_board_layout.py`、`tools/migrate_phone_input_hitboxes.py` 是一次性离线迁移工具，正常开发和运行不需要执行。重新执行会覆盖导入结果，已经人工调整过的场景和资源应先另存；来源 JSON 保留用于等价性回归。

验证场景迁移（把 `godot` 替换为本机引擎路径）：

```sh
godot --headless --path . --script res://tests/match_scene_composition_test.gd
godot --headless --path . --script res://tests/native_board_scene_test.gd
godot --headless --path . --script res://tests/board_layout_resource_test.gd
godot --headless --path . --script res://tests/board_camera_profile_integration_test.gd
godot --headless --path . --script res://tests/spatial_scene_composition_test.gd
godot --path . --script res://tests/match_graphical_smoke.gd -- build/scene-smoke.png --practice
```

图形 smoke 可附加 `--phone` 验证手机场景分支；这不能替代 Android 真机测试。

需要真实窗口验证正常开局时，显式运行 `godot --path . --script res://tests/match_opening_graphical_test.gd -- build/graphical-opening`。它通过生产输入路由注入鼠标事件，检查选牌/取消/确认换牌、进入首回合及窗口缩放，输出截图和报告后关闭窗口；不会加入后台 CI，也不模拟操作系统的物理鼠标。

区域布局使用 `pose + local_bounds`：移动或缩放区域会同时改变槽位和命中范围；结束回合按钮也只有一个区域 Transform。资源和子资源的 revision 变化会使布局/输入缓存失效，包括同帧修改数组和字典的情况；空闲刷新复用已生成数据。配置验证会报告非法的槽位数、重复区域、相机裁剪面和宽高比锚点，修复配置后可继续使用。

日常验证统一后台执行，不启动图形 Godot 窗口：

```sh
python3 ci/run_regression_tests.py /Applications/Godot.app/Contents/MacOS/Godot match_scene_composition_test.gd match_tween_lifecycle_test.gd opponent_policy_test.gd opponent_action_commit_test.gd board_lazy_loading_test.gd layout_resource_revision_test.gd
python3 ci/test_windows_staging.py
```

该 runner 直接调用引擎并固定使用 `--headless`，关闭显示与音频，逐项输出 PASS，完整日志写入 `build/`。图形 smoke 是另行显式运行的工具；后台测试不会验证像素、GPU 性能或实际声音。对局只清理自己持有的 Tween，重开/退出不再中断同树其他界面的动画。

本轮资源编辑正确性和生命周期改造已增加到 Android 的后台回归列表。项目默认使用 Mobile 渲染器，电脑预览与 Android/iOS 覆盖配置保持一致；渲染器选择不改变平台布局和输入策略。Mobile 与 Forward+ 在加载期间提前准备现有攻击、伤害、死亡和召唤材质及透射变体，首次动态创建的网格/材质仍需单独检查管线编译。Mobile 的旧卡面、棋盘和特效已接入成对的颜色数值/渲染目标适配，Compatibility 保留原分支；修复与离屏对照记录见 [Mobile 视觉还原](ci/mobile-visual-restoration.md)。HDR 中间混合的饱和截断仍有差异，显存带宽及真机持续 120 FPS 尚未验收。

默认对局直接在 Godot 视口内混合。手机布局让棋盘和角色共用 3D 世界，桌面布局在正交角色视口内绘制棋盘背景。Mobile 和 Forward+ 使用 `GPUParticles3D` 播放死亡尘雾。`render_quality/shared_match_world=false` 可用于和双色合成路径做对照。

只面向移动端发布时，对局规则、卡牌、战斗、音频和大部分表现代码继续共用。桌面专用布局、Windows 发布和基准工具可在停止维护该目标后单独清理；开发电脑仍需运行手机布局的预览。现有 Windows 发布工具暂时保留，继续在独立副本中明确使用 Compatibility，并只启用发布所需导出插件。新工作目录构建可用 `--include-untracked`，正式 CI 默认只复制 Git 跟踪文件。

支持运行时编辑会增加少量 revision 检查成本；同进程 A/B 中空闲布局刷新中位数约从 11.1µs 变为 23.7µs，未逐帧重建布局几何。这是局部 CPU 检查结果，不能据此推断整体 FPS 或 Android 真机性能。

已删除 `scripts/` 中十份无调用的历史 `.qa-original` / `.detail-original` / `.s3-original` / `.thread-v1` 备份；旧版本仍可从 Git 历史取回。被来源记录引用的卡面快照及仍被运行时消费的逆向数据继续保留。

输入路由组件只处理硬件事件、多指占用和手势阈值，通过语义信号交给对局提交；加载门关闭时取消当前硬件手势，重开会清理触摸占用。兼容测试的 `_unhandled_input` 入口仍委托同一个路由，不会重复提交点击。

固定 HUD 通过 `MatchHudState` 接收单向视图快照，不持有 `game` 或规则对象。位置、面板、Label、字体和样式在 HUD 场景中编辑；旧世界绘制使用的字体仍由 Presentation 的字体属性控制。手机名字的历史绘制适配器隔离在 HUD 子节点中。

`CardCatalog` 提供独立的卡牌配置快照，`PortraitLibrary` 负责按来源共享原图与裁切图，并保留全部 58 个兼容头像槽位。`practice_definitions` 是练习基表；普通对局仍在原流程中通过 `classic_flow_cards.additional_definitions()` 覆盖同 ID 定义。共享阴影/卡牌轮廓数学与有界网格缓存位于 `scripts/presentation/card_geometry.gd`，旧调用入口保持兼容。

`tools/serialize_card_catalog.gd` 仅用于把脚本默认目录重新导出为 `.tres`，会覆盖已有目录配置；正常编辑 `classic_catalog.tres` 时不需要执行。

战场和后置合成由场景中两个 `Node2D` 的 `_draw()` 驱动。画布通过 `view_requested` 信号让表现组合器在实际绘制前准备视图，保留 Tween/异步更新的采样时机。`world_state_adapter.gd` 将对局事实转换成复用的类型化视图资源；`post_spatial_state_adapter.gd` 准备有序卡牌绘制清单。renderer 只接收视图、画布、绘图资源与明确的绘制回调，不持有对局或规则对象。

卡牌、单位状态、瞄准提示分别通过 `CardViewAdapter` / `UnitViewAdapter` / `TargetingViewAdapter` 生成最终显示事实，再交给对应 renderer。场景组合器直接把画布传给它们，不再经过 `game.gd` 的演员绘制方法，也不再修改其兼容 `draw_target`。适配器复用临时视图资源，须在每次 prepare 后同步绘制，不能把同一临时视图存为多对象快照。卡面缓存、原生 3D 屏蔽、标签遮挡、伤害色、睡眠和瞄准状态仍保留原语义。旧流程 UI 仍使用兼容目标，复杂 3D 演员及来源播放器尚未全部转换为独立演员场景。

通用图形操作集中在 `draw_primitives.gd`，字体/纹理绑定由 `DrawResources` 提供，面板样式缓存仍有数量上限。`transient_effects_view.gd` 接收显式特效数组并复用浮动数字轮廓；随机记录的生成和对局时钟仍由原入口控制。已删除没有生成入口的旧命中/死亡碎片绘制及空的手牌描边调用；`death_ghosts` 空通道保留给现有回放协议。此拆分没有测量或宣称整局 FPS 提升。

`shadow_renderer.gd` 独立绘制兼容阴影，每张投影阴影的十二层共用一次姿态计算，保留原轮廓和静止网格缓存。标题布局复用已有字形槽位，实际绘制和基准回归共用同一套计算公式。正常对局不再请求重绘没有自定义内容的游戏根节点及提示容器。已移除未接入场景或运行脚本的旧 `summon_release_fx.gd` 及其专用描边接口、无调用的旧辉光/盾形几何和音频序列入口；历史来源记录保留，旧实现可从 Git 历史取回。阴影回归核对 960 组完整轮廓的逐字节摘要，标题/姿态和演员回归在后台画布中验证，不代表 GPU 像素或真机性能验证。
