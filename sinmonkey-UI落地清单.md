# 悟悟兄弟（sinmonkey）· UI 进引擎落地清单

> 作者：银橙AI（游戏 UI 设计师）｜引擎：Godot 4.6.2｜依据：`assets/ui/*.png` 实测 + `autoload/ui_theme.gd`（v1.2）
> 本文覆盖「入口 E · 落地交付」：切图规格 / 九宫格参数 / 图集分组 / 命名清单 / Godot 4 配置写法。
> 障碍物与怪物模型替换属**美术 / 地图范畴**，不在本专家职责内，见文末「美术交接简报」，已留待对应专家执行。

---

## 一、结论先行

1. **UI 资源已齐**：`assets/ui/` 共 **18 张 PNG**，按钮三态 / 进度条 / 面板 / 标题横幅全套，素材源自 Kenney《UI Pack - Adventure》Double（**2×**）版本，CC0。
2. **九宫格参数已落地在 `ui_theme.gd`**，本文将其固化为权威表（具名值，左上右下），与代码完全一致，可直接复核。
3. **图集非强制**：UI 资源极小（总计约 170KB 像素量），Godot 4 按纹理自动合批；仅 Web 导出想压请求数时再启用，启用需改 `ui_theme.gd` 的 `load(path)` 为 `AtlasTexture`。
4. **适配基准 = 源尺寸 ÷ 2**（Kenney Double）。逻辑尺寸表见第六节，设计分辨率待你确认（见「待确认项」）。
5. **障碍物 / 怪物替换 = 美术范畴**：现有障碍物 4 家族 × 3 尺寸；怪物 `frog/`（蛤蟆）保留，其余待替换。交接简报在第七节。

---

## 二、资源清单（实测尺寸）

| 文件 | 源尺寸 | 类别 | 九宫格 | 当前挂载点（`ui_theme.gd`） |
|---|---|---|---|---|
| `bar_bg.png` | 64×32 | 进度条底 | ✅ LR16/TB8 | ProgressBar / XpBar / WillBar 背景 |
| `bar_blue.png` | 64×32 | 经验条填充 | ✅ LR16/TB8 | XpBar fill |
| `bar_gold.png` | 64×32 | 棍意条填充 | ✅ LR16/TB8 | WillBar fill |
| `bar_red.png` | 64×32 | 生命条填充 | ✅ LR16/TB8 | ProgressBar fill |
| `btn_normal.png` | 96×48 | 按钮·常态 | ✅ 8 | Button.normal |
| `btn_hover.png` | 96×48 | 按钮·悬停 | ✅ 8 | Button.hover / focus |
| `btn_pressed.png` | 96×48 | 按钮·按下 | ✅ 8 | Button.pressed |
| `btn_disabled.png` | 96×48 | 按钮·禁用 | ✅ 8 | 所有 disabled 共用 |
| `btn_primary_normal.png` | 96×48 | 主按钮·常态 | ✅ 8 | PrimaryButton.normal |
| `btn_primary_hover.png` | 96×48 | 主按钮·悬停 | ✅ 8 | PrimaryButton.hover / focus |
| `btn_primary_pressed.png` | 96×48 | 主按钮·按下 | ✅ 8 | PrimaryButton.pressed |
| `btn_danger_normal.png` | 96×48 | 危险按钮·常态 | ✅ 8 | DangerButton.normal |
| `btn_danger_hover.png` | 96×48 | 危险按钮·悬停 | ✅ 8 | DangerButton.hover / focus |
| `btn_danger_pressed.png` | 96×48 | 危险按钮·按下 | ✅ 8 | DangerButton.pressed |
| `panel_dark.png` | 128×128 | 面板底板 | ✅ 8 | Panel / PanelContainer |
| `panel_light.png` | 128×128 | 面板底板（浅） | ✅ 8 | **预留**，当前代码未挂，可作浅色卡片 |
| `panel_corners.png` | 128×128 | 四角装饰 | ❌ 不切 | 居中 / 四角摆放的装饰层 |
| `title_banner.png` | 512×128 | 标题横幅 | ✅ LR48/TB8 | TitleBanner.panel |

**像素预算**：按钮 10×96×48 ≈ 46KB 像素量；进度条 4×64×32 ≈ 8KB；面板 3×128×128 ≈ 48KB；横幅 512×128 ≈ 64KB。合计 < 170KB，**完全不需要为性能图集化**，图集仅为 Web 导出减少 HTTP 请求数。

---

## 三、切图规格

- **整张不切**：无（所有功能图要么九宫格，要么是装饰）。
- **九宫格（必须）**：全部按钮 / 进度条 / 面板 / 标题横幅。圆角 + 描边 + 可伸缩底板，绝不为每种宽度画一张。
- **装饰不切**：`panel_corners.png` 是四角花饰，按 `TextureRect`/`TextureButton` 直接摆，不做九宫格（切了反而把花饰拉变形）。

---

## 四、九宫格参数表（Godot 4 · 具名值 · 左上右下）

> ⚠️ 顺序铁律：Godot 4 的 `texture_margin_*` 是**左 / 上 / 右 / 下**。Unity 是左下右上、Cocos 是左右上下——跨引擎务必写具名值，绝不写位置序列。

| 资源 | left | top | right | bottom | 依据 |
|---|---|---|---|---|---|
| `btn_*` / `panel_*` | 8 | 8 | 8 | 8 | 圆角弧 5px + 描边 3px = 统一 8px |
| `bar_*` | 16 | 8 | 16 | 8 | 竖条转横条后左右是 R16 半圆帽，上下仅 8 |
| `title_banner` | 48 | 8 | 48 | 8 | 左右留 48 保帘幕垂坠，上下直边仅 8 |
| `panel_corners` | — | — | — | — | 不切九宫格 |

**内容内缩（content_margin，已有代码）**：左右 = margin；上下 = `max(4, margin×0.5)`。作用：贴图描边不被文字压住。

---

## 五、图集分组方案

**推荐：默认不图集**（Godot 按纹理合批，资源太小无收益）。如需 Web 优化，按下表分 2 张图集（各 1024×512 足够）：

| 图集 | 包含 | 尺寸占用 |
|---|---|---|
| `ui_buttons` | 10 张按钮 + 4 张进度条 | 按钮 96×48 ×10，条 64×32 ×4 |
| `ui_panels` | `panel_dark` / `panel_light` / `panel_corners` + `title_banner` | 128×128 ×3，512×128 ×1 |

**启用前提**：把 `ui_theme.gd` 里 `load(UI_DIR + name)` 改为引用 `AtlasTexture`（见第六节第 5 条）。不启用时维持现状即可，零改动。

---

## 六、命名规范

兼容现状、可叠加，约定如下后缀（现状文件已符合，仅缺 `@2x` 可选补）：

```
ui_<类别>_<名称>[_<状态>]@<倍率>.png
  <类别>  = btn | bar | panel | title
  <状态>  = normal | hover | pressed | disabled | primary | danger
  <倍率>  = @2x   （Kenney Double，标识源为 2×）
```

示例：`btn_primary_hover@2x.png`、`bar_gold@2x.png`。**现有文件名无需重命名**，本规范用于后续新增资源（如 Web 导出追加的高分屏 `@3x`）。

---

## 七、Godot 4 落地配置写法

### 1. 导入设置（`.import` / `ProjectSettings`）
UI 贴图统一：
- `import/scene` = false，类型 **Texture2D**
- `compress/mode` = `vram_compressed`（或 `lossless` 若追求零损）
- `mipmaps/generate` = **false**（UI 不随距离缩放，关掉更锐、省显存）
- `process/filter` = **true**（Kenney 是抗锯齿美术，保留线性过滤）
- `process/repeat` = **false**（AtlasTexture 内引用时由 atlas 控制）

### 2. StyleBoxTexture（已写在 `ui_theme.gd`，参数复核见第四节）
`_box(name, margin_lr, margin_tb)` 生成 `StyleBoxTexture`，设置 `texture_margin_*` 与 `content_margin_*`。**注意**：Godot 4 的 `texture_margin_*` 是 `float`，传 `int` 编译不报错但运行时会整块失效（按钮退回灰方块）。代码已用 `float(margin)` 处理，无需改。

### 3. 全局主题挂载（已做）
`ui_theme.gd` 在 `_ready()` 用 `ThemeDB.get_default_theme()` 一次性改默认主题，主菜单 / 商城 / 结算 / 选关 / 图鉴 / 修行录 全覆盖。无需逐界面塞 theme。

### 4. 多分辨率适配（设计分辨率待确认，见文末）
素材为 2×，逻辑尺寸 = 源 ÷ 2：

| 资源 | 逻辑尺寸（1×） |
|---|---|
| 按钮 | 48×24 |
| 进度条 | 32×16 |
| 面板 | 64×64 |
| 标题横幅 | 256×64 |

`ProjectSettings` 建议：
- `display/window/stretch/mode` = `canvas_items`
- `display/window/stretch/aspect` = `expand`（或按你窗口比例选 `keep`）
- 界面用 `custom_minimum_size` 给**逻辑像素**，九宫格贴图自动拉伸填充，与分辨率解耦。
- 字号阶梯已定（标题 34 / 副标题 22 / 正文 16 / 辅助 13 / 数值 18），行高 1.4，按钮最小点击区 88×88（触屏下限，桌面 52 高够用）。

### 5. 启用 AtlasTexture 的写法（仅 Web 优化时）
```gdscript
# 在 ui_theme.gd 顶部预建图集引用，替换 _box 里的 load(path)
var atlas_buttons := load("res://assets/ui/ui_buttons.tres") as Texture2D
func _box_atlas(atlas: Texture2D, region: Rect2, ml, mt, mr, mb) -> StyleBoxTexture:
    var sb := StyleBoxTexture.new()
    var at := AtlasTexture.new()
    at.atlas = atlas
    at.region = region            # 该图在图集里的像素矩形
    sb.texture = at
    sb.texture_margin_left = float(ml); sb.texture_margin_top = float(mt)
    sb.texture_margin_right = float(mr); sb.texture_margin_bottom = float(mb)
    return sb
```
> 用 Godot 编辑器「Import as Atlas」或 `TextureAtlas` 资源生成 `ui_buttons.tres` / `ui_panels.tres`，再回填每张图的 `region`。

---

## 八、美术交接简报（障碍物 / 怪物 · 归 game-artist / map-generator）

> 以下为本专家给出的**结构规格与交接清单**，实际生成需切到对应专家执行。我不生成角色 / 怪物 / 场景插画。

### A. 场景障碍物（map-generator / game-artist）
**现状**：`assets/tiles/` 已有 **4 家族 × 3 尺寸**，整块贴（非九宫格），走 `obstacle.gd`（layer 4；玩家 mask=4、敌人 mask=6）：
`obs_boulder` / `obs_rock` / `obs_stump` / `obs_stele` @ 32 / 48 / 64。

**你要「多加点不一样的」——建议新增家族（同 32/48/64 三尺寸、透明底、复用现有深棕木 / 石灰调色板）：**

| 新家族 | 形态 | 备注 |
|---|---|---|
| `obs_crate` / `obs_barrel` | 木箱 / 酒桶 | 与圆石区分明显 |
| `obs_pillar` | 石灯柱 | 可加顶部暖光点 |
| `obs_brazier` | 火盆 | 配 `effect_pool` 挂火星粒子 |
| `obs_thorn` / `obs_icespike` | 荆棘丛 / 冰锥 | 关卡主题化（第四关可用冰） |
| `obs_bonepile` / `obs_crystal` | 枯骨堆 / 水晶簇 | 妖域氛围 |

**落地规格**：命名 `obs_<family>_<size>.png`；尺寸严格 32/48/64（与碰撞体对齐）；layer 4、非九宫格、整块 `TextureRect` 摆；调色板与现有 `obs_rock` 一致避免突兀。

### B. 怪物模型替换（game-artist）
**保留**：`assets/enemy_sprites/frog/`（蛤蟆，frame_0–4，64×64，你点名要留）。
**待替换**：`assets/enemy_sprites/tiny_anim/` 下 16 家族（bone / brute / captain / ember / golem / grunt / halberd / judge / robot / spitter / tianjiang / warden / wraith / wumian / yecha / yeti）。

**替换规格（交接给 game-artist）：**
- 帧尺寸 **64×64**（与 frog 同，碰撞半径公式 `新scale = 旧命中半径/(16×0.31)` 沿用）；
- **2 帧走路**，接入现有 `_gen_walk.py` 程序化管线（不要手画多帧导致抖动）；
- 透明底、CC0 合规、**不模仿任何在版权保护内的 IP / 已上线游戏怪物版式**；
- 命名 `tiny_anim/<family>/frame_0.png`、`frame_1.png`（保持现有目录结构，避免改 `enemy.gd` 的 `TYPES` 引用）；
- 第四关 4 兵种 wraith / judge / yecha / wumian 优先，因其是当前主线终点。

### C. 提示词包（交接用，供 game-artist / map-generator 直接跑）
> 版权红线：全部为**原创 CC0 风格**描述，不模仿任何在版权保护内的 IP / 已上线游戏怪物版式。透明底、无文字、与现有 `obs_rock` / Tiny Creatures 同调色板（深棕木 / 石灰 /  earthy）。

**新障碍物（每个出 32 / 48 / 64 三尺寸，整块贴非九宫格）：**
- `obs_crate`：木质板条箱，做旧木纹，earthy brown，正面视角
- `obs_barrel`：木酒桶带金属箍，earthy brown，正面视角
- `obs_pillar`：细长石灯柱，grey stone + 顶部暖光点
- `obs_brazier`：石质火盆，grey stone 盆 + 橙红余烬光
- `obs_thorn`：荆棘丛，深绿带刺
- `obs_icespike`：冰锥簇，淡蓝半透晶体
- `obs_bonepile`：枯骨 / 颅骨堆，灰白
- `obs_crystal`：紫晶簇，半透宝石

**通用提示词模板（ImageGen，替换 `<name>`）：**
```
Game asset, <name>, front view, clean pixel-art matching Kenney Tiny Tiles,
earthy brown / grey stone palette, flat shading, transparent background, no text, no UI
```

**怪物替换（Tiny Creatures 同源，64×64、2 帧走路，接 `_gen_walk.py`）：**
```
Small monstrous creature "<family>", side-view 2-frame walk cycle, flat cartoonish
pixel-art, consistent with Kenney Tiny Creatures pack style, earthy palette,
transparent background, no text, no IP characters
```
> 落地：生成后裁到 64×64，跑 `_gen_walk.py` 抽 2 帧走路；命名 `tiny_anim/<family>/frame_0.png`、`frame_1.png`，保持 `enemy.gd` 的 `TYPES` 引用不变。

---

## 九、待确认项（已确认 / 待定 分离）

| 项 | 状态 | 说明 |
|---|---|---|
| 九宫格参数 | ✅ 已确认 | 见第四节，与 `ui_theme.gd` 一致，勿擅自改 |
| 命名规范 | ✅ 已确认（兼容现状） | 新增资源按第六节 |
| 设计分辨率（逻辑基准） | ⏳ 待定 | 影响适配表与 `custom_minimum_size` 复核，请给窗口基准（如 1280×720 / 1920×1080） |
| 哪些怪物要替换 | ⏳ 待定 | 你点「丑的」，可勾选 16 家族清单（建议先换第四关 4 兵种） |
| 替换风格锚点 | ⏳ 待定 | Tiny Creatures 同源(CC0) / 全新原创 / Kenney Monster Pack |
| 是否启用图集 | ⏳ 待定 | 默认不启；Web 导出压请求数时再启 |

---

_标注：本文九宫格数值与 `ui_theme.gd` v1.2 逐行核对一致；UI 资源为 Kenney《UI Pack - Adventure》Double 版，CC0。怪物 / 障碍物生成为美术范畴，已留交接简报，需切 game-artist / map-generator 专家执行。_
