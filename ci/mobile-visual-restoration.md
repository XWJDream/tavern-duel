# Mobile 视觉还原记录（2026-11-18）

默认渲染器继续使用 Mobile；以同一工作树的 Compatibility 分支为视觉基准。此次修改覆盖旧卡面、棋盘、战斗材质、文字、遮罩及透射合成，不改变粒子数量、网格、动作时序或规则。保留原有未提交的渲染器、材质预热、Android CI 与 Windows staging 修改；未提交、发布或导出安装包。

## 实现与边界

- `shaders/legacy_color_domain.gdshaderinc` 为 Mobile 保留旧公式所用的编码 RGB/数值纹理，关闭实际 Color 参数的自动线性转换。Compatibility 保留原 sampler、uniform 提示及 GL inverse 算法。共修改 220 份 shader 资源，另有新的缓存卡面 shader。
- `scripts/legacy_color_domain.gd` 只对明确选中的空间目标启用 HDR 传输：棋盘、卡面及独立 alpha mask、回合横幅空间层等尚未成对改造的目标。主角色、硬币、开场/tooltip 和结果的源世界保留原节点及设置，实际 C/T 绘制改为下面的 UNorm 镜像。战斗 RTT 和 ScreenEffects 捕获也使用 UNorm 传输。主 Canvas、glyph Canvas、最终合成及后处理继续使用 LDR。
- 实际颜色与数值向量分别处理。纹理 ST、光照方向、SH、相机和向量数组保持原类型；误加 Color 提示会丢失场景中序列化的 Vector4 值。GPU 回归检查包含真实棋盘材质的光照方向和 ST。
- 桌面烘焙手牌通过 `legacy_baked_card.gdshader` 显示，避免 StandardMaterial3D 再次解码缓存纹理。保留原 StandardMaterial 的绑定接口，缓存刷新同步更新实际显示材质。
- 回合横幅的混合 2D/3D 目标使用原始文字纹理 sampler；内置 Label3D 调制色和非黑白数值 clear 也在接口处适配。动态 mask、透射、反射/cull 变体继承 shader 分支；动态 mip/wrap sampler 重写保留新的宏。
- 保留旧 inverse 的源 RGB 范围限制，并以 `LEGACY_COVERAGE` 恢复 GL UNorm 的源 alpha 截断。这是旧目标的数值语义，不改变原公式参数或粒子数量。开场主目标与独立 tooltip 目标均适配，换牌红叉不会再被额外编码成橙色。

- 战斗 RTT 和 ScreenEffects 的独立 RGB/alpha 捕获现在恢复逐次目标截断：Mobile 4.7 的非 HDR 3D 内部目标为 RGB10 UNorm，内部按 RGB/2 存储。仅为捕获生成的不可变 shader 变体在 fragment 末尾写入 `2*ALBEDO`，捕获环境的线性 tonemap exposure 固定为 `0.5`，合成 pass 再解码 sRGB 传输。清屏颜色也按同一比例处理。这个固定比例用于抵消引擎内部传输，不修改特效亮度参数；普通空间材质和最终 Canvas 不应用它。Compatibility 不应用缩放/解码，继续使用原 RGBA8 路径。实际 alpha 单独存于 RGB，因此内部 2 位 framebuffer alpha 不参与当前 `_AddAlpha=false` 的重建。
- RGB10 与 GL RGB8 的逐次量化仍不同，LDR 传输也有往返误差；本实现恢复饱和语义，不声称逐位相同。引擎依据为 [4.7.2 Mobile 目标格式](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/renderer_rd/forward_mobile/render_forward_mobile.cpp#L458) 和 [内部亮度比例](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/renderer_rd/storage_rd/render_scene_buffers_rd.cpp#L861)。已核对 4.7.1 对应源码的格式/比例相同；真实 GPU 像素复核使用本机 4.7.2。

采用成对的输入/目标适配，没有全屏 gamma 滤镜、逐卡调色或特效降级。渲染器宏使用 Godot 的 [shader preprocessor](https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/shader_preprocessor.html)；HDR 目标行为参见 [Viewport.use_hdr_2d](https://docs.godotengine.org/en/4.7/classes/class_viewport.html#class-viewport-property-use-hdr-2d)。

## 继续修复：主场景 C/T

`native_combat_transmission.gd` 在 Mobile 中为颜色 C 和 RGB 透射 T 使用成对的 UNorm 目标。C 镜像只复制渲染几何和材质状态，原场景继续拥有动画、粒子、输入、音频和规则。原颜色视口禁止绘制；主合成、硬币、开场/tooltip 和结果层读取实际 C 输出，不再采样废弃的原颜色纹理。Compatibility 的游戏场景保留原渲染路径。

- 旧版无光照 shader 仅在派生 C 材质中应用捕获比例；T 的 multiply 使用相同比例，其他混合的 T 辐射项保持零。共享 shader 缓存以派生代码区分 C/T，原 shader 及 uniform 值不被修改。
- 内置无光照材质在镜像中通过浮点 albedo uniform 传输比例；有光照材质在镜像中使用成对的灯光、环境光及 emission 比例，再由固定 exposure 抵消。原灯光、环境和材质资源保持原值。环境原生 setter 不触发 `Resource.changed`，因此直接比较源存储值，跟踪动态参数变化。
- `Label3D` 的调制色经过顶点缓冲，不能用越界颜色传输比例。C 保留源调制色，在 deferred 字形重建后、绘制前设置镜像自身各字形表面的浮点 albedo uniform；不修改源文字材质。测试覆盖描边、颜色和淡出重建。
- 开场正文与描边此前优先级相同，会因后端和材质 ID 排序而互相覆盖。现在明确描边先画、正文后画；这项文字兼容修复同时应用于 Compatibility 与 Mobile，字形、源正文颜色和淡出时序保持原值。
- 新增 headless 生命周期检查，覆盖源材质隔离、动态灯光/环境/材质、根节点和视口替换、原视口绘制状态恢复，以及绘制回调的退出/重新入树。

原始独立 HDR 目标的数值反例仍保留为诊断；修复发生在实际成对世界的渲染路径。尚未成对改造的棋盘、卡面和混合 2D/3D 横幅目标不能据此视为已恢复逐次截断。C 增加镜像节点和参数同步，虽然替换了原 C 的绘制，没有测定当前真机上的 CPU、显存和带宽成本。

## 本轮 UI 定点复核（不以 FPS 为目标）

继续补查棋盘机关、卡牌放大/费用变色、横幅淡出中重入、回合按钮黄/绿/灰切换；手机、桌面和 1760×810 宽屏共新增 **253 帧 A/B 对照**，游戏状态、归一化事件及新增 UI 状态均一致。单独保存棋盘、卡面、按钮、横幅及字形缓存纹理，对比 RGB、alpha 和局部覆盖区，避免整帧平均值掩盖小区域问题。

发现并修复两类横幅问题，生产改动仅在现有两份横幅 shader：

1. 四次 AA 采样会使源 alpha 超过 1。GL normalized 目标在混合前截断，而 Mobile HDR2D 会继续外插混合。`final_aa_gradient.gdshader` 通过已有 `LEGACY_COVERAGE` 恢复 Mobile 的边界语义，保持源 AA 采样与参数不变。
2. 渐变色、阴影色由 GDScript `Color` 传入，之前未禁用 HDR2D 的自动线性化。现在使用 `LEGACY_COLOR_VALUE` 保留旧公式的数值域。引擎依据是 [Godot 4.7.2 material uniform 写入](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/renderer_rd/storage_rd/material_storage.cpp#L795)：用户提供的值在 HDR 路径使用 linear-color 转换，除非指定 color_conversion_disabled。三个原始字形缓存的 RGBA 两端逐字节一致，差异来自后续合成。

同一完整显示帧中，横幅 alpha 覆盖区 RGB MAE 从 **1.7182 → 1.1811 → 0.1839 → 0.0571**，依次对应原始状态、alpha 修正、渐变色修正和阴影色修正。完整采样的最终覆盖区误差最高 **0.0571 色阶**，手机/桌面/宽屏一致；横幅输出 alpha 对照无差异。没有改变字形、布局、粒子数、时序或源美术参数。

| 新采样组 | 帧数 | 整帧 RGB MAE（0–255） | 局部 alpha 覆盖区 RGB MAE 上限 |
| --- | ---: | --- | ---: |
| 手机卡牌放大/费用变色 | 30 | 0.491–0.982 | 0.4804 |
| 桌面卡牌放大/费用变色 | 30 | 1.021–1.287 | 0.4804 |
| 手机棋盘机关/随机门槛 | 47 | 0.545–0.656 | 0.5803 |
| 桌面棋盘机关/随机门槛 | 41 | 0.971–1.016 | 1.0322 |
| 手机横幅淡出/重入 | 17 | 0.524–0.591 | 0.0571 |
| 桌面横幅淡出/重入 | 17 | 0.974–1.058 | 0.0571 |
| 1760×810 横幅 | 17 | 0.425–0.496 | 0.0571 |
| 手机按钮黄/绿/灰切换 | 18 | 0.205–0.599 | —（使用完整场景对照） |
| 桌面按钮黄/绿/灰切换 | 18 | 0.968–1.044 | 0.5533 |
| 1760×810 按钮切换 | 18 | 0.221–0.513 | —（使用完整场景对照） |

局部覆盖区定义为两图 alpha 的并集大于 1/255，不包含零 alpha 的加法星光；星光仍纳入完整 RGB 指标和整帧截图。该指标用于定位横幅主体/文字，不等于整个特效的逐像素等价。卡牌覆盖火球、森金、弓箭手，费用以原有重绘接口经历原值→绿色 0→红色 12→原值，并确认重新烘焙；棋盘确认真实 collider 输入路径与随机门槛打开，未直接绕过碰撞触发最终状态。

最终证据为 `build/offscreen-probe/mobile-ui-consistency-results.json`，列出 **22 个**验收 GPU 进程及对应输出。全部检查 fresh guard 标记、实际 renderer、退出 0、零可见窗口、零前台激活、完整日志无 ERROR/SCRIPT ERROR。对照目录包括 `compare-ui1-card/`、`compare-ui2-board/`、`compare-ui2-card-desktop/`、`compare-ui2-board-desktop/`、`compare-ui7-banner/`、`compare-ui7-banner-desktop/`、`compare-ui8-banner-wide/` 和各按钮组。

两端 GPU 数值回归从 27 扩为 **30 项**，新增真实 Canvas AA 的 alpha 越界、非白渐变 Color、非黑白阴影 Color 检查；结果 `final-ui7-mobile-pixels.json` / `final-ui7-compat-pixels.json` 均通过，每端仍检查 245 份 shader 资源。改动后通过 5 项针对性的 headless 回归（render pipeline、post-spatial adapter、hand highlight、opening layer、shader path/material）和 3 项 Windows staging 测试，`git diff --check` 通过。

前轮 142 帧 C/T 场景证据独立保留在下节，不把旧横幅像素指标当成本轮修正后的结果。本轮选定的卡牌、机关与按钮状态未发现新的明显布局/颜色差异，因此没有仅因独立目标仍使用 HDR 就继续扩大渲染改造。未穷举每张卡、58 个头像槽、所有语言、皮肤、质量选项和设备驱动；当前结论是这些真实 UI 样本肉眼基本一致。

## 前轮检查与证据（C/T 阶段）

引擎为本机官方 Godot 4.7.2，Apple M3。手机截图是该 GPU 上的 QA phone 平台分支，并非 Android/iOS 真机。Android 工作流仍使用 4.7.1；未触发远程 CI。

- Android 工作流列出的 **67 项 headless 回归**通过；另通过 `source_opening_layer_test.gd`、`archer_prepared_scene_test.gd` 和新增的 `bounded_world_lifecycle_test.gd`，共 **70 项不同的逻辑/材质检查**。最后的视口/环境/相机回退、输出适配和文字顺序修改又通过各自针对性检查。Windows staging 的 **3 项** Python 测试与 `git diff --check` 通过。
- 两个实际 GPU renderer 各通过 **27 个数值色块**，包括成对世界的上溢后乘法、减法下溢后相加、alpha/multiply、彩色背景上的透射、内置无光照/环境光材质和带描边文字的淡出重建。两个截断反例都得到约 **0.502**。源材质、灯光及环境值不被覆盖。原始独立 HDR 的已知反例仍以不同的明确预期保留，并不算等价证明。每个 renderer 还加载/语法检查 **245 份**生产 shader 资源；该数量不代表所有管线和变体都已经绘制或预热。
- 以固定 1/60 游戏时钟、同一生产操作、状态和动作帧比较，共 **142 帧 A/B 的状态与归一化事件一致**。Gameplay 的 Compatibility 路径未改变，部分使用本工作树已验证的 GL 基准；开场在确定描边顺序后两边重新捕获。并排图为 Compatibility / Mobile / 绝对差分 ×4。下面的整帧 RGB MAE 单位为 0–255 色阶，是样本统计，不代表像素完全相同。

| 采样组 | 帧数 | 整帧 RGB MAE（0–255） | 对照目录（`build/offscreen-probe/` 下） |
| --- | ---: | --- | --- |
| 核心/英雄技能 | 50 | 0.208–0.910 | `compare-world4-core/` |
| 状态/横幅/并发 | 19 | 0.310–0.833 | `compare-world4-extra/` |
| 致死/胜利结算 | 8 | 0.291–0.847 | `compare-world4-endgame/` |
| 烈焰风暴 | 9 | 0.332–0.842 | `compare-world4-flamestrike/` |
| 魔爆术 | 8 | 0.556–0.663 | `compare-world4-arcane/` |
| 腐蚀术 | 9 | 0.209–0.571 | `compare-world4-corruption/` |
| 1760×810 烈焰风暴 | 9 | 0.314–0.734 | `compare-world4-wide/` |
| 开场/换牌/硬币/收牌 | 13 | 0.416–1.405 | `compare-world5-opening/` |
| 桌面静态/攻击/火球 | 17 | 0.973–1.380 | `compare-world3c-desktop/` |

总结果在 `build/offscreen-probe/mobile-visual-restoration-latest-results.json`，逐帧截图/状态/事件在各运行目录的 `manifest.json`。数值结果为 `final-world5-mobile-pixels.json` / `final-world5-compat-pixels.json`。比较脚本 `ci/compare_mobile_visuals.py` 检查帧集合、状态及归一化事件，依赖 NumPy 与 Pillow，不启动引擎。事件比较仅忽略异步加载前 `match_opening` 的负引擎帧偏移，原值保留在 manifest。

默认 Mobile 桌面 smoke 通过：实际 renderer 为 Mobile，材质准备 **69/69**、preparer warnings 为空，攻击伤害 **5→3**。最终证据引用的 **21 个 GPU 进程**均验证 fresh guard 标记、退出 0、实际 renderer、零可见窗口、零前台激活，完整日志无 ERROR/SCRIPT ERROR。游戏采样还检查 C/T 无 warnings、原 C 禁止绘制；烈焰风暴确认 ScreenEffects 真正在绘制，腐蚀术确认模式 4 的 RTT 有几何、输出纹理且无 unsupported materials。普通 GDScript 的既有编译警告不等于运行错误；没有将整份日志声称为零 warning。

本轮 `world2-mobile-extra` 组合采样在 **240 秒**截止，未完成，因此不计入通过结果；monitor 未发现可见窗口或前台激活。维持原 guard 和时限，拆开重跑状态/横幅/并发与致死/结算后通过。早期文字颜色/描边探索截图与尚未明确背景/同步的色块试验也不计入最终像素验收。最终未依靠延长监控或普通窗口启动完成复核。

前轮 RTT 诊断数据仍保留：第 45 帧最先偏离的是 256×256 捕获，Mobile RGB 最大约 6.34、alpha-in-RGB 最大 **33**，GL 截断到 1；只在整段捕获结束后 clamp 无法恢复被后续 multiply 衰减前的截断。RTT 修复后当时同帧整图 MAE 从 **11.596 降到 0.475**，各层解码数据和统计为 `bounded-capture-stage-results.json`，并排图为 `compare-bounded2-flamestrike/`。进一步改造主 C/T 后，以本页新表为当前结果，不能把旧阶段的 MAE 当成新一轮逐帧结果。

旧 `mobile-visual-restoration-results.json` 是最初仍有烈焰风暴残差的快照；`mobile-visual-restoration-capture-results.json` 保存主 C/T 改造前的 RTT 修复阶段。以 latest 结果为准。截图读回、监控墙钟和固定模拟帧数都不是目标设备 FPS 证据。

## 仍有差异及未验收项

1. **HDR 与 GL UNorm 的逐次饱和不等价。** 已用真实 GPU 反例验证：0.8 加 0.8 再乘 0.5，GL 为约 0.5，Mobile 浮点目标为约 0.8。战斗 RTT/ScreenEffects 及主角色、硬币、开场/tooltip、结果 C/T 的这类差异已由 UNorm 路径修复；棋盘、卡面和混合横幅等独立目标仍未全面改造，不能据此声称所有叠加组合等价。本轮对照已覆盖选定的卡面重绘、棋盘随机动作和横幅重入，实际发现的横幅颜色问题已修复；独立 HDR 本身不代表还存在必须迁移的可见错误。shader 的源颜色/alpha clamp 无法替代每次目标写入的截断。
2. Mobile 半精度、MSAA、滤波、边缘/文字栅格化和旧 GL 的逐次量化仍产生局部差异。原有未翻译材质、StandardMaterial3D 的照明/纹理回退，以及所有特殊组合尚未逐一验收。不能据静态资源计数声称运行时覆盖完整。
3. 成对 C/T 增加几何和材质镜像、环境/灯光及参数同步；原 C 的绘制已关闭，但没有测定当前真机的 CPU、显存和带宽成本。剩余 HDR 目标也有显存压力。没有调整原有 MSAA、粒子数或目标尺寸预算。
4. 已采样 1440×810 与 1760×810 两种目标，但尚未证明所有宽高比/分辨率、全部 58 个兼容头像槽、所有卡牌、不同质量选项和交互式并发排列一致；未验证物理触摸、声音或 Android/iOS 驱动。
5. **没有当前真机持续 120 FPS、热稳定性或显示呈现验收。** 截图读取耗时、监控墙钟和历史 Android 报告都不能作为本轮 FPS 证据。

历史额外 CPU smoke `phone_board_interaction_smoke.gd` 依赖缺失的旧 `/tmp/hearthstone-37-android-audit/...` fixture 和输出目录，未通过，不计入上述通过项。探索期间的 shader 宏/采样器、手牌解码和数值向量提示问题均已修正。开场必须在新进程中从生产 normal 入口启动；早期直接切 flow 的试验产生了旧 renderer 引用错误，其日志和截图不用于验收。

## 强制无窗口复核方式

本轮没有普通 Godot 图形启动。真实 GPU 全部经过子进程专用的 `fail_closed_ui_guard.dylib` 和外部 monitor：窗口/NSAlert/sharedApplication 分配在引擎 main 前即被阻止；同时监测可见窗口和前台激活。原 guard 和原 90 秒 monitor 未修改。冷编译曾超过 90 秒，因此另编译 `visual_monitor.swift`，唯一变动为期限 240 秒，保留全部 guard 与监控逻辑。

所有 GPU 进程串行运行，必须检查 fresh `.guard-ready`、实际 renderer、退出码、`visible_window_max=0`、`active_samples=0`、`terminated_for_ui=false`，并扫描完整日志无 `ERROR:` / `SCRIPT ERROR:` / `UI_GUARD_BLOCKED` / `UI_GUARD_FATAL`。普通 headless 只用于逻辑/解析检查，不能验收 GPU 像素。

本机已验证的调用形式（路径全部使用绝对路径；不可删除安全参数、改成普通窗口启动或用隐藏/最小化补救）：

```sh
OFFSCREEN_UI_GUARD_LIB=/Users/kali/tavern-duel/build/offscreen-probe/fail_closed_ui_guard.dylib \
 /Users/kali/tavern-duel/build/offscreen-probe/visual_monitor \
 /Users/kali/tavern-duel/build/offscreen-probe/recheck-monitor.json \
 /Users/kali/tavern-duel/build/offscreen-probe/recheck.log \
 /Applications/Godot.app/Contents/MacOS/Godot \
 --embedded --debug --ignore-error-breaks \
 --path /Users/kali/tavern-duel --audio-driver Dummy \
 --script res://tests/mobile_visual_suite.gd \
 --log-file /Users/kali/tavern-duel/build/offscreen-probe/recheck.engine.log \
 -- phone /Users/kali/tavern-duel/build/offscreen-probe/recheck idle,attack,fireball
```

Compatibility 对照只增加 `--rendering-method gl_compatibility`，使用新的输出路径。开场单独传 `opening`；数值检查使用 `res://tests/legacy_color_domain_gpu_test.gd`，用户参数为绝对输出前缀。嵌入显示与 guard 是本机 4.7.2 的版本相关验证工具；这些脚本本身不能阻止一个已经发生的普通窗口启动，所以启动参数和 launcher 同样不可省略。guard/monitor/截图都留在忽略的 `build/`，没有修改引擎签名或系统安全配置。
