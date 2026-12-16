# 悟悟兄弟（sinmonkey）· UI 规格与修复记录

> 作者：银橙AI（游戏 UI 设计师）｜引擎：Godot 4.6.2｜设计分辨率 **1280×720**（`canvas_items` stretch）
> 风格锚点：Kenney《UI Pack - Adventure》（CC0）暖羊皮纸 + 深棕木 + 金
> 本文管**界面版式 / 对比度 / 状态矩阵 / 动效贴图**；切图与九宫格参数见 `sinmonkey-UI落地清单.md`（两份不重叠）。

---

## 一、结论先行

1. 修了 **8 处实际问题**，其中 2 处是「整页空白」级别的**静默 bug**（不报错、测试全绿）。
2. pixelfx 动效从 5 个扩到 **21 个**，覆盖命中 / 暴击 / 死亡 / 拾取 / 大招 / 冲刺 / 无敌 / 回血 / 波次清空 / 精英出场 / 减速 / 持续伤害 / 范围爆炸 / 落雷 / **棍法刀光 / 炮击落点 / 荆棘反伤 / 三关 Boss 狂怒 / 无面瞳光**，共 **3.0MB**。
3. 所有量化项达标：标题与导航最小间距 **16px**、返回按钮距底 **13px**、正文对比度 **≥4.5:1**。
4. 全套回归（content / guard / smoke / ui / avoid）**0 错误**。

---

## 二、已确认规格（v1.8，勿擅改）

| 项 | 值 | 依据 |
|---|---|---|
| 设计分辨率 | 1280×720 | `project.godot` viewport 实测 |
| 顶部导航条 | y = 20–64（6 颗 110×44，间距 12，右边距 20） | 实测 `get_global_rect()` |
| 内容安全区顶 | **y = 68**（导航底 + 4px 呼吸） | `_mk_page()` 的 `TOP_SAFE` |
| 内容安全区底 | 返回按钮底 ≤ **707**（余 13px） | 最差页 codex/deeds 实测 |
| 子页行距 | 8（原 12，为补回 68px 安全区） | 651 → 627，7 子项 × 4px |
| 页面标题 | 34px（原商城 32 已统一） | 字号阶梯「标题」档 |
| 正文 / 辅助 | 16px / 13px | `ui_theme.gd` FS_BODY / FS_HINT（v1.11 归并后 14px 已并入 13） |
| 正文对比度 | 亮底(206,179,141) 压深木 → **≥4.8:1**；橙棕(160,110,57) 压深木 → **4.81:1** | WCAG AA 4.5:1 |
| 按钮点击区 | 110×44（桌面口径） | 触屏层自绘圆键直径 96–112（v1.10），见「待定」备注 |
| 列表行高 | 图鉴/技能库 38，修行录 40 | 61/37 条的滚动长度与密度折中 |

---

## 三、修复清单（8 项）

| # | 问题 | 量化依据 | 改法 |
|---|---|---|---|
| 1 | **介绍页、战绩页正文整片空白** | `_intro_col.get_node_or_null("IntroBody")` 只查一层，而正文被 ScrollContainer 包住 → 恒 null → 静默 return | 改用成员引用 `_intro_body` / `_record_body` |
| 2 | **技能库/图鉴/修行录标题被导航压住** | 标题 y=42/34/34，导航底 64 → 压 20–30px | `_mk_page` 加 `offset_top=68` + 行距 12→8 |
| 3 | **技能库列表白底白字** | 浅色 `RARITY_COLOR` 压亮米色按钮面（206,179,141） | 新增 `LIST_RARITY_INK`（深木/深蓝/深紫） |
| 4 | **修行录列表只剩勾、文字看不见** | 未选中项 `flat=true` 无底板，深木字压深绿背景 | 底板常驻 + 字色表达达成态，去掉 `modulate` 压暗 |
| 5 | **商城文字看不清** | 浅蓝白 on 橙棕 = **2.49:1** | ShopView 四档 `INK_*` 深棕系 + 关阴影 |
| 6 | 滚动条是突兀浅灰竖线 | 各页右侧竖线，与暖棕皮肤不搭 | `ui_theme.gd` 统一 V/HScrollBar：轨道半透明暗、滑块暖金细条 |
| 7 | 设置页排版松散、右侧大片空白 | 滚动容器 900 宽、内容 586 宽居左 | 随全局安全区一并收紧（行距 8） |
| 8 | 页面标题字号不统一 | 商城 32，其余 34 | 统一 34 |

> 修复前后对照图：`_pages_audit.png`（7 页拼图）

---

## 四、pixelfx 动效规格（14 个）

来源 `github.com/patch-gg/pixelfx`（MIT，244 个代码生成像素特效）。流程：`tools/render.mjs --sheet --no-actor` → `_pixelfx_bake.py` 裁帧重排 → `assets/fx/`。

| key | pixelfx id | 帧数 | 帧尺寸 | 显示缩放 | 接入点 |
|---|---|---|---|---|---|
| hit | impacts/hit-spark | 16 | 136×80 | 0.80 | `enemy.apply_damage` |
| crit | impacts/crit-hit | 28 | 216×136 | 0.70 | 同上（is_crit） |
| death | spawn/poof | 30 | 112×92 | 0.90 | `enemy._spawn_death_fx`（Boss ×1.35） |
| pickup | pickups/collect-burst | 30 | 112×108 | 0.70 | `xp_gem._collected` |
| burst | holy/sunburst | 30 | 128×128 | 1.20 | `player.release_slam` / `_level_up`(×0.6) |
| dash | arcane/blink-out | 20 | 136×96 | 0.80 | `main.spawn_dash_trail` |
| wave | ui/confetti | 24 | 200×140 | 0.90 | `main._on_wave_cleared` |
| heal | holy/heal | 24 | 80×104 | 1.00 | `player._check_banana_input` |
| bloom | holy/heal-aoe | 20 | 256×136 | 0.70 | 连锁爆炸(tint 绿) / 莲花爆炸(tint 粉) |
| bolt | lightning/lightning-strike | 18 | 240×264 | 0.80 | `weapons` 落雷 |
| elite | spawn/summon-rise | 24 | 176×116 | 0.90 | `main._spawn_elite` |
| slow | status/frozen | 20 | 72×64 | 1.00 | `enemy.apply_slow`（仅首次） |
| dot | status/burning | 20 | 72×80 | 1.00 | `enemy.apply_dot`（仅首次） |
| shield | holy/divine-shield | 20 | 88×84 | 1.00 | `player._start_dash` |
| slash | melee/spin-slash | 22 | 208×104 | 0.75 | `player.release_slam`（金 tint） |
| pow | explosions/cartoon-pow | 24 | 184×144 | 0.70 | `CannonShot._explode` |
| thorn | nature/thorns | 24 | 232×92 | 0.70 | `player.take_damage` 荆棘反伤（提亮 tint） |
| nova | ice/frost-nova | 20 | 288×192 | 0.70 | `_enter_phase2` · 雪人王 |
| smite | holy/smite | 22 | 224×176 | 0.70 | `_enter_phase2` · 巡天将 |
| eclipse | shadow/eclipse | 26 | 160×144 | 0.85 | `_enter_phase2` · 无面 |
| void | shadow/void-orb | 24 | 168×160 | 0.80 | `_fire_snow_barrage` 无面瞳光 |

**规则**：
- 缩放口径 = 小妖视觉高约 50px 的 **1.5–2 倍**（70–130px）。第一版按 0.45–0.7 试过，实机只有 40px 几乎看不见。
- 锚点用导出 JSON 的 `pivot`，运行时 `Sprite2D.offset = pivot − frameSize/2`，否则火花会飘到一边。
- 高频状态（减速/持续伤害）只在「从无到有」播一次，否则会把 48 个池槽瞬间打满。
- 同一张表用 `tint` 复用（bloom 绿/粉各一处），不额外占体积。
- **tint 也要按背景校验对比度**：白蓝刀光压在草地/雪地上几乎看不见（tint 成金）、深绿荆棘压在绿地上等于隐形（提亮到 1.7/2.1/1.5）。素材本身"好看"不代表放进关卡看得见。
- **Boss 狂怒按关卡色系分派**：冰蓝不进天阙、紫黑不进雪原（雪人王 nova / 巡天将 smite / 无面 eclipse）。

---

## 五、资源与命名

| 目录 | 内容 | 命名 |
|---|---|---|
| `assets/ui/` | 18 张（按钮三态/进度条/面板/横幅） | `btn_<variant>_<state>.png` |
| `assets/codex/` | 61 张图鉴图标（64×64 统一底板） | `<kind>_<id>.png`，realm 用索引 |
| `assets/fx/` | 14 张动效表（8 列网格） | `<key>.png`，key 见上表 |

生成器（都可重跑，输出可复现）：`_codex_icons.py`、`_pixelfx_bake.py`、`_pixelfx_fetch.py`。

---

## 六、Godot 落地要点

1. **全局主题**：`ui_theme.gd` 用 `ThemeDB.get_default_theme()` 一次改，主菜单/商城/结算/选关/图鉴/修行录全覆盖。
2. **九宫格具名值**：`texture_margin_*` 是**左上右下**（Unity 是左下右上、Cocos 是左右上下）。按钮/面板 8、进度条 L/R16 T/B8、横幅 48/8。
3. **ScrollContainer 铁律**：子节点**不能纵向 `EXPAND_FILL`**（高度会被钉死成可视高度，内容再多也不滚）；内容会增长的页面一律「上滚动 + 按钮钉底」。
4. **跨层节点用成员引用**：`get_node_or_null("X")` 只查直接子节点，被 ScrollContainer 包一层就恒 null（本次两处静默空白就是这么来的）。
5. **动效对象池**：`EffectPool` 48 槽 `Sprite2D` + `hframes/vframes` 切帧，`TEXTURE_FILTER_NEAREST`，池满丢弃不 new 节点。

---

## 七、待定项（本次未动）

| 项 | 现状 | 建议 |
|---|---|---|
| ~~字号阶梯归并~~ | **已完成（v1.11）**：5 档（标题 34 / 副标题 22 / 正文 16 / 辅助 13 / 数值 18）全走 `UITheme.FS_*`；两个文档化例外——SINMONKEY 品牌主标 66px、HUD 兵器格微字 9/10/12px | 后续调字号只改 ui_theme.gd 五个常量 |
| 触屏点击区 | 最小 110×44 | 局内触屏层已达标（v1.10：圆键 96–112 + 命中宽容 10px，guard_test §7 断言）；菜单页仍桌面口径，等真机反馈再重排 |
| 滚动条自动隐藏 | 内容略超就常驻 | 可改「滚动时显示、静止 1s 隐藏」 |
| 其他子页面细节 | 技能库详情/修行录详情未逐条审 | 需按本轮方法再做一轮逐页审计 |

---

## 八、复现与验证

```bash
# 全部回归
"...exe" --headless --path <项目> --quit-after 3000  res://content_test.tscn
"...exe" --headless --path <项目> --quit-after 5000  res://smoke_test.tscn
"...exe" --headless --path <项目> --quit-after 6000  res://ui_test.tscn
"...exe" --headless --path <项目> --quit-after 200   res://guard_test.tscn
"...exe" --headless --path <项目> --quit-after 60000 res://avoid_test.tscn

# 重新生成动效表（改 SPECS 后）
python _pixelfx_bake.py
"...exe" --headless --path <项目> --import
```

> 新增了 14 张动效表：发网页版前必须重新 `--export-release "Web"` 并**重跑 `_make_gz.js`**，否则服务器发的还是旧包。
