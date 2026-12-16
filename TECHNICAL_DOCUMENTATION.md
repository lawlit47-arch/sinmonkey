# 《悟悟兄弟》技术文档

> 引擎：Godot 4.6.2 stable（config_version=5，渲染器 `gl_compatibility`，2D）
> 项目路径：`D:\monkey - 副本 (2)\sinmonkey`　入口场景：`res://start_screen.tscn`
> 文档状态：与当前代码一致（2026-10-17 关卡制重构后）

---

## 1. 项目结构

```
sinmonkey/
├── project.godot                 引擎配置（autoload / 显示 / 渲染）
├── start_screen.tscn / .gd       主菜单 + 介绍页 + 设置页 + 蟠桃园
├── level_select.tscn / .gd       选关（含解锁判定）
├── main.tscn / .gd               战斗竞技场：波次调度、相机、升级调度、结算
├── player.tscn / .gd             哥哥（玩家，单人）
├── weapons.gd                    武器管理器 + 8 种武器 + 5 种投射物
├── enemy.tscn / .gd              敌人（含精英 / Boss）
├── xp_gem.tscn / .gd             经验桃
├── burst_sweep.gd                神级棍法横扫特效
├── effect_pool.gd                火花 + 伤害飘字对象池
├── hud.gd                        战斗 HUD（代码构建）
├── upgrade_screen.tscn / .gd     三选一升级界面（代码构建）
├── result_screen.tscn / .gd      结算界面
├── pause_menu.tscn / .gd         暂停菜单
├── smoke_test.tscn / .gd         自动化冒烟测试（非游戏入口）
├── content_test.tscn / .gd       内容回归测试（强制装载全部内容实跑）
├── guard_test.tscn / .gd         渲染守护自检
├── balance_sim.tscn / .gd        平衡性模拟（双关卡 × 双手法档）
├── autoload/
│   ├── render_guard.gd           节点名 RenderGuard：灰屏自检与后端回退
│   ├── game_state.gd             节点名 GameState：香蕉币 / 局外成长 / 设置 / 存档
│   ├── sfx.gd                    节点名 Sfx：程序化音效
│   ├── upgrade_db.gd             节点名 UpgradeDB：卡池 / 武器 / 标签 / 数值结算 / 通灵引子
│   ├── deed_db.gd                节点名 DeedDB：修行录 33 条道行与纯函数判定（v0.8 / v0.10）
│   ├── run_stats.gd              节点名 RunStats：演武录单局统计与判语（v0.9，纯内存不写盘）
│   ├── lore_db.gd                节点名 LoreDB：全部剧情文本
│   └── level_db.gd               节点名 LevelDB：关卡与波次配置
├── ui/
│   ├── lore_overlay.tscn / .gd   非阻塞剧情字幕浮层
│   └── diag_overlay.tscn / .gd   RenderGuard 诊断面板
├── brother.gd                    【已废弃】弟（v0.2 角色，2026-10-17 移除）
├── bond_link.gd                  【已废弃】羁绊连线（v0.2 机制）
└── assets/                       （沿用原始素材，未新增）
```

---

## 2. 自动加载（Autoload）与节点分组

| Autoload | 职责 |
| --- | --- |
| `RenderGuard` | 启动 2.5s 后每 0.5s 采样视口颜色数，连续 3 次 ≤2 判为灰屏，自动按回退链重启（默认 → ANGLE/D3D11 → OpenGL3 → Forward+ → Mobile） |
| `GameState` | 香蕉币、5 条局外成长线、局内设置、`flags` 关卡解锁标记、`ConfigFile` 存档（`user://wuwu_save.cfg`）、单局结算与最佳记录、**图鉴解锁**、**轮回劫排行榜** |
| `Sfx` | 运行时合成 16bit PCM 波形（正弦 / 方波 / 噪声 / 扫频），14 个 `AudioStreamPlayer` 轮转播放；`set_enabled()` 供设置页开关 |
| `UpgradeDB` | 30 张升级卡（8 武器 + 22 被动）、8 种武器元数据、5 个标签与套装阈值、抽卡加权、属性结算 |
| `LoreDB` | 序章、每关开场字幕、Boss 台词、按波次的里程碑、按关卡 + 胜负的结局、轮回劫文本与轮回祝福文案 |
| `LevelDB` | 关卡列表、每波的敌人配置与血量/伤害/移速倍率、每关的节奏参数、解锁判定、**轮回劫的程序化波次生成（纯函数 + 缓存）** |

**节点分组（groups）**用于解耦跨节点查找：

| 分组 | 加入者 | 用途 |
| --- | --- | --- |
| `player` | 玩家 | 敌人索敌、经验桃吸附、特效归属 |
| `enemy` | 全部敌人 | 武器的范围判定遍历 |
| `arena` | `main.gd` | 投射物与棍法特效的父节点、Boss 召唤回调、屏幕震动接口 |
| `effect_pool` | `EffectPool` | 任何地方取特效池 |
| `enemy_projectile` | 敌人弹体 | 平衡 bot 的躲弹判定 |
| `xp_gem` | 经验桃 | 平衡 bot 的拾取判定 |

---

## 3. 主要节点职责

### 3.1 `main.tscn`

```
Main (Node2D, group="arena")
├── Background (Sprite2D)      运行时创建，纹理居中贴世界 (0,0)、scale=2，z=-20
├── Camera2D                   zoom 1.35，指数插值跟随，带 offset 震动
├── Player (player.tscn)
├── HUD (CanvasLayer, hud.gd)
└── EffectPool (Node2D)
```

运行时额外挂载（作为 `Main` 子节点）：`LoreOverlay`、`UpgradeScreen`、`ResultScreen`、`PauseMenu`、敌人、经验桃、投射物、棍法特效。

### 3.2 `player.tscn`

```
Player (CharacterBody2D, group="player", layer=1, mask=0)
├── AnimatedSprite2D           idle_1..8 / run_1..8 / dodge_1..6 / attack_1..8
├── CollisionShape2D           CapsuleShape2D r=16 h=26（仅用于自身体积，不参与碰撞阻挡）
└── WeaponManager (Node2D)     weapons.gd
```

`mask=0` 是刻意的：玩家不被敌人阻挡，伤害走距离判定，避免幸存者类常见的"被怪堆卡死"手感问题。

---

## 4. 核心机制的实现方式

### 4.1 棍意（核心）

- **累积**（`player.add_will()`）：由 `WeaponManager.deal()` 在每次命中时统一转发，武器本身不用关心。击杀额外加 `WILL_ON_KILL`。
- **衰减**（`player._update_will()`）：最后一次命中后有 `WILL_GRACE` 宽限，之后按 `WILL_DECAY` 每秒衰减。这保证"躲着不打 = 变弱"。
- **神级棍法**（`player.release_slam()`）：以自身为圆心的 `core` 圈 + 垂直于 `facing` 的 `±reach` 横扫带（胶囊判定，用静态函数 `_dist_to_segment`）。释放瞬间给 0.35s 无敌，并按 `burst_keep` 保留部分棍意。
- 返回值改为 `bool`（是否真的放出去了），测试脚本据此计数。

### 4.2 武器

- `WeaponManager._process()` 统一 `tick(delta)` 所有武器，暂停场景树时自动停止。
- 武器是 `weapons.gd` 内的内部类，继承同一个 `WeaponBase`（提供 `area()` / `cooldown()` / `origin_node()`）。
- **所有伤害都经过 `WeaponManager.deal()`**：统一处理暴击、撕裂 DoT、减速、击退缩放、音效节流（每 60ms 最多一次）与棍意累积。
- 投射物（回旋镖 / 毫毛针 / 炮弹 / 落雷预警 / 云迹）**挂到 `arena`** 而不是玩家，否则会跟随玩家位移。
- 弟移除后 `WeaponManager.setup(p)` 只接受玩家一个参数，`origin_node()` 恒返回玩家。

#### 4.2.1 兵器通灵（v0.7）的数据流

```
UpgradeDB.EVOLUTIONS            ── 定义：兵器 → 通灵名 / 等级门槛 / 引子心得
      │
      ├─ roll_options() 动态生成伪卡 {"id":"e_<兵器>", "kind":"evolve", "max":1}
      │    条件：evolve_ready(owned, wid) == true（兵器等级≥req 且 拥有引子 且 未通灵）
      │
      ├─ make_card() 渲染成【通灵】卡（independent 的标签与等级行由 upgrade_screen 特判）
      │
      ▼
player.apply_upgrade("e_staff")  ── owned["e_staff"] += 1
      │
      ▼
WeaponManager.sync_levels(owned) ── found.attach(self, lv, int(owned["e_"+wid]) > 0)
      │
      ▼
WeaponBase.evolved = true        ── 各子类的 tick() / _draw() / 投射物 setup() 读取它
```

关键约定：

- **`e_<兵器>` 不进任何属性表**。`apply_passives()` 与 `count_tags()` 都按 id 匹配，
  未登记的 id 自然被跳过——于是通灵对既有四层属性模型的扰动是 0。
- **`attach()` 先落 `evolved` 再调 `on_attach()`**：`on_attach()` 会按 `evolved`
  决定节点数量与配色（例如回旋棍多一根金箍），顺序反了会保留旧外观。
- **`power_snapshot()` 是给测试留的接口**：每个武器子类把此刻真正参与战斗的数值
  摊成字典，`content_test` 在同一等级下比对通灵前后两份快照，
  专治"标志位写了却没人读"这类静默失效。
- **`evolve_ready()` 必须是纯查询**：`roll_options()` 每次重抽都会调它，
  里面不能有任何随机或副作用。

### 4.3 属性模型（四层叠加，统一重算）

```
stats = base_stats()
      + 局外成长（GameState.meta）
      + 被动（UpgradeDB.apply_passives）
      + 套装（UpgradeDB.apply_set_bonuses，依据 tag_counts）
```

每次 `apply_upgrade()` 都调用 `recalc_stats()` 全量重算，而不是就地累加。

### 4.4 敌人

- 单一 `Enemy` 类 + `behavior` 字段切换行为：`chaser` / `charger` / `spitter` / `tank` / `boss` / `warden`。
- **护甲（armor）**：`final = max(amount × (1 − armor), amount × 0.20)`。下限 20% 是硬性保险——否则高护甲 Boss 在低构筑下会变成完全无解。
- 敌人之间用物理层互相推挤（`layer=2, mask=2`），实现廉价但有效的分散。
- Boss 残血 65% / 35% 通过 `arena.spawn_minions()` 回调生成小弟（仅 `warden` 行为；Boss 已改为弹幕）。

**Boss 弹幕形态（`TYPES.<id>.barrage`）**

| 值 | 形态 | 每轮弹数 | 使用者 |
| --- | --- | --- | --- |
| `cross`（默认） | 四条径向射线，每轮整体旋转 0.34–0.46 rad | 4 | 雪人王、巡天将 |
| `beam` | 一条（二阶段三条）直线光柱，沿弹道连续 5 发 | 5 / 道 | 无面 |

两种形态共用同一条状态转移路径（`chase → snow_windup → snow_fire → chase`），
只有发射函数与预警绘制分支。**新逻辑 = 新的卡关可能**，所以宁可复用状态机也不给新 Boss 另写一套。

> ⚠️ `beam` 的弹体必须**沿弹道向后排**（`46 − 74k`）而不是向前排（`46 + 74k`）。
> 向前排时第 5 颗会直接生成在 342 像素外的玩家身上——那是无法闪避的瞬间伤害；
> 向后排时整串压在 Boss 体积内，一颗一颗从枪口吐出，玩家至少有 1–2 秒反应时间。

### 4.5 波次状态机（`main.gd`）

```
idle ──_start_wave(0)──> spawning ──队列放完──> clearing ──场上清空──> intermission
                                                                            │
                            下一波 <────────────────────────────────────────┘
clearing（最后一波清空）──> done（_finish(true)）
```

| 字段 | 含义 |
| --- | --- |
| `wave_index` / `wave_total` | 当前波次与总波数，HUD 直接读 |
| `wave_state` | `idle` / `spawning` / `clearing` / `intermission` / `done` |
| `_spawn_queue` | 本波待放出的敌人类型队列（已洗牌，避免同类型扎堆） |
| `all_spawned()` | 供 HUD 区分"还在出怪"与"只剩残兵" |
| `remaining_this_wave()` | 场上存活 + 队列剩余 |

**连续升级的坑（已修）**：`tree_exited` 触发时父节点仍处于"拆除子节点"流程中，立刻 `add_child` 会被引擎拒绝并打印 `Parent node is busy setting up children`。因此 `_on_upgrade_closed()` 只置标志位，实际续弹走 `_continue_upgrades.call_deferred()`。

### 4.6 存档

`ConfigFile` 写 `user://wuwu_save.cfg`，七个 section：`progress`（香蕉币、最佳记录、局数）、`meta`（五条成长线）、`settings`（三个局内开关）、`flags`（关卡解锁标记）、`codex`（图鉴）、`endless`（轮回纪录与 Top5）、`deeds`（修行录，v0.8）。

**坑（已修）**：读 `flags` 前必须 `cfg.has_section()`，否则首次运行时 `get_section_keys()` 会报 `Cannot get keys from nonexistent section` 并中断整个读档流程。

**坑（v0.8 已修）**：路径用的是变量 `GameState.save_path`（默认 `SAVE_PATH`）而不是常量。
原因：`unlock_codex` / `record_endless` / `unlock_deed` 内部都会调 `save_game()`，
而测试为了验证落盘必须临时打开 `codex_writable` 闸门——只要它们写的是真实路径，
测试数据就进了玩家存档，而且**还原不回去**（下次测试会把脏数据当成"还原前的状态"
再写一遍，污染只增不减）。实测轮回排行榜被写成 5 条一模一样的 `16|160.0|106|26`。
测试期间统一指到 `user://_content_test_save.cfg`，测完删掉。

### 4.7 程序化音效

`Sfx._make()` 合成 16bit 单声道 PCM：按波形写入 `PackedByteArray`，加 `pow(1-t, 1.8)` 包络防爆音，写进 `AudioStreamWAV`。缓存复用，项目零音频素材依赖。

---

## 5. 关键参数

### 5.1 棍意（`player.gd` 顶部常量）

| 常量 | 值 | 含义 |
| --- | --- | --- |
| `WILL_MAX` | 100 | 满槽阈值 |
| `WILL_ON_HIT` | 1.3 | 每次命中的累积量（受 `will_rate` 缩放） |
| `WILL_ON_KILL` | 6.0 | 每击杀的额外累积 |
| `WILL_DECAY` | 15 /s | 停手后的衰减速率 |
| `WILL_GRACE` | 1.2 s | 最后一次命中后的衰减宽限 |

### 5.2 关卡与波次（`autoload/level_db.gd`）

波次表字段：

| 字段 | 含义 |
| --- | --- |
| `spawn` | 敌人类型 → 数量 |
| `elite` | 本波精英（字符串或数组） |
| `elite_hp` | 精英血量倍率（**不**叠波次 `hp`） |
| `hp` / `dmg` / `spd` | 本波血量 / 接触伤害 / 移速倍率 |

关卡级字段：

| 字段 | 第一关 | 第二关 |
| --- | --- | --- |
| `waves` | 5 波 | 20 波 |
| `inter`（波间休整） | 4.0 s | 2.5 s |
| `batch`（每批数量） | 7 | 11 |
| `gap`（批次间隔） | 1.1 s | 0.70 s |
| 末波 `hp` | 1.10 | 5.00 |
| 末波 `dmg` | 1.12 | 3.80 |
| 末波 `spd` | 1.00 | 1.45 |

三个整关总闸（`wave()` 里统一乘，各自一条独立维度）：

| 总闸 | 作用 | 可调方式 |
| --- | --- | --- |
| `hp_scale` | 整关血量曲线**平移** | 关卡字段 / `--hpscale=` |
| `press`（+`late_from`） | 后段斜率，同时抬**血量**与**接触伤害** | 关卡字段 / `--press=` |
| `dmg_scale`（v0.7 新增） | 整关接触伤害**平移**（不碰血量） | 关卡字段 / `--dmgscale=` |

`dmg_scale` 的来历：第四关复核时发现血量与 press 都已饱和（§8.3 老结论，这次又撞了一次），
唯一还能压通关率的是接触伤害，而此前没有对应旋钮，只能逐波手改 20 行 `dmg`。

### 5.2.1 兵器通灵（`autoload/upgrade_db.gd` 的 `EVOLUTIONS`）

| 兵器 | 通灵形态 | 门槛 | 引子心得 |
| --- | --- | --- | --- |
| staff | 定海神针 | Lv.6 | `p_area` |
| boomerang | 千钧蕉轮 | Lv.6 | `p_cd` |
| aura | 灼日桃环 | Lv.6 | `p_regen` |
| needle | 万针归宗 | Lv.6 | `p_critdmg` |
| cannon | 破界金箍 | Lv.6 | `p_damage` |
| thunder | 九霄雷动 | Lv.6 | `p_dot` |
| lotus | 莲华心印 | Lv.6 | `p_willrate` |
| cloud | 云海无涯 | Lv.6 | `p_speed` |

通灵卡的 id 是 `e_<兵器>`，权重 320（普通卡 100、史诗 9）——**大概率但不是必中**。

### 5.3 竞技场常量（`main.gd`）

| 常量 | 值 | 含义 |
| --- | --- | --- |
| `MAX_ENEMIES` | 96 | 同屏上限（安全阀） |
| `SPAWN_DISTANCE` | 760 | 出生距离（相对玩家的环） |
| `ENRAGE_AFTER` / `ENRAGE_LEFT` | 18 s / 3 | 清场超时且残兵 ≤3 → 狂躁（移速 ×1.6、护甲 ×0.5、远程放弃站位） |
| `EXECUTE_AFTER` | 30 s | 再超时 → 决断，挂持续伤害直到死亡 |
| `EXECUTE_FRAC_*` | 0.25 / 0.10 / 0.05 | 决断每秒掉血 = 最大生命 × 该比例（小兵 / 精英 / Boss） |

### 5.4 经验曲线（`player._xp_needed()`）

`4 + ⌊3.6 × 等级^1.2⌋`（单级成本）→ Lv1≈7，Lv5≈28，Lv10≈61，Lv20≈135，Lv27≈191；
累计到 Lv.5≈63、Lv.10≈267、Lv.20≈1198、Lv.27≈2309。
（2026-10-17 夜由 `5 + 4.5·Lv^1.3` 下调：旧曲线下 230 秒 607 杀仅 Lv.11，一局约 10 次升级，31 张卡的构筑多样性展不开。）

### 5.5 局外成长（`autoload/game_state.gd` 的 `META_DEFS`）

| key | 名称 | 基础价 / 每级涨幅 / 上限 |
| --- | --- | --- |
| hp | 铜头铁臂（+14 生命） | 40 / 35 / 8 |
| dmg | 力拔山河（+6% 伤害） | 55 / 45 / 8 |
| speed | 筋斗云（+3% 移速） | 35 / 30 / 6 |
| will | 心有灵犀（+8% 棍意充能） | 60 / 50 / 6 |
| greed | 蟠桃缘（+10% 经验 / +15% 币） | 50 / 40 / 6 |

### 5.5.1 修行录（`autoload/deed_db.gd` 的 `DEEDS`，v0.8）

30 条，五分类（启程 6 / 战场 7 / 兵器 6 / 悟道 6 / 轮回 5），奖励合计 2180 币。

判定入口是 `DeedDB.evaluate(id, ctx) -> bool`，**纯函数**（只读 `ctx` 与 `GameState`
的只读快照，不写任何状态）。`ctx` 由 `main._finish()` 组装：
`won / endless / level_index / wave_reached / wave_total / kills / level / time /
boss_killed / owned / evolved`。

三条实现约束：

- **写盘只在 `GameState.unlock_deed()`**：判定保持纯函数，`content_test` 才能用
  假成绩单直接断言每条分支。
- **判定放在图鉴补录之后**：「妖物志」这类条目读的是图鉴完成度，
  `_sync_codex_from_owned()` 本局刚补录的条目必须已经落进 `GameState`。
- **不设"全部达成"这一条**：功德圆满是算出来的状态（`deed_count() >= count()`），
  不是第 31 条——自指条目会让覆盖率断言变复杂。

`content_test` 的覆盖率断言要求每一条至少被 4 张极端成绩单之一命中，
专治"表里加了一条、`match` 里忘了写分支"（兜底 `return false` 是安全方向，
反向断言抓不到——所以 v0.10 那三条武志道行另外补了**反向用例**：
条件写反（`>=` 写成 `<=`）时覆盖率照样全绿）。

v0.10 起 `ctx` 多三个字段：`runs`（该关挑战次数）、`broken`（本局破纪录项数）、
`clean`（判语是否只有 `clean`）。它们来自武志与演武录，headless 下为空/默认值。

### 5.5.2 演武录（`autoload/run_stats.gd`，v0.9）

autoload 名 `RunStats`，**纯内存不写盘**，`main._ready()` 每局 `reset()`。
埋点 8 处：输出（`enemy.apply_damage`）、持续伤害（`_update_dot`）、击杀（`_die`）、
承伤含当时最大生命（`player.take_damage`）、棍法 / 冲刺、走位（`move_and_slide()` 后
实际位移）、险境与峰值同屏（`main._process` tick）、输出归因（`WeaponManager` tick 前
`set_source`）。

两条约束：

- **统计不得回头影响战斗**：全部埋点单向累加，不参与任何数值计算，
  所以它对四关配平是零扰动（改动前后基线应完全一致）。
- **输出归因是近似值**：飞行物是独立节点，在自己 `_process` 里命中，
  那一帧的来源可能已切到下一件武器。只用来回答"输出大致集中在哪件兵器上"。

`verdicts(snap)` 返回 1–2 个 flag id，文案在 `LoreDB.REVIEW`（两边 key 集合由
`content_test` 断言相等，防止"加了判语忘了写文案"）。

### 5.5.3 武志（`autoload/game_state.gd` 的 `RECORD_METRICS` 与 `[records]` 节，v0.10）

六项纪录指标定义在 `GameState.RECORD_METRICS`（`dir=1` 越大越好 / `dir=-1` 越小越好），
存档编码为一行扁平字符串：

```
runs|clears|wave|kills|dps|lives|danger|streak|best_time
```

与轮回劫排行榜同一套做法——`ConfigFile` 对复杂嵌套 Variant 的序列化在版本间不一致。
`dir=-1` 的两项（挨打 / 险境）用哨兵 `-1`（`NO_RECORD`）表示"尚无纪录"：
这两项本身不可能为负，不用 `INF` 是因为 `ConfigFile` 对 inf 的序列化同样不稳。

写入入口 `GameState.record_run(level_index, snap, won, wave, survive)` 返回
`cur / best / broken / first / first_clear / runs / clears / best_time / new_best_time`，
**不可写（headless）时返回空字典且连内存都不记**——与 `unlock_codex` 同一个教训。

调用顺序：`main._finish()` 里 `record_run()` 必须排在 `_evaluate_deeds()` 之前，
否则修行录那三条永远差一局。`content_test` 用源码级断言钉住这个顺序
（headless 下返回值区分不出"没调用"和"被闸门挡了"）。

### 5.6 局内设置（`GameState.SETTING_DEFS`）

| key | 名称 | 默认 |
| --- | --- | --- |
| sfx | 音效 | 开 |
| shake | 屏幕震动 | 开 |
| dmgtext | 伤害数字 | 开 |

---

## 6. 重要技术决策

| 决策 | 选择 | 原因 |
| --- | --- | --- |
| UI 构建方式 | 全部用代码构建，`.tscn` 退化为"节点+脚本" | 手写 `.tscn` 的锚点/布局极易出错；本次共 6 个界面，代码构建可复用工厂函数并统一风格 |
| 关卡数据 | 集中在 `LevelDB`，逐波写死 | 波次制的核心卖点是"能精确配平"，配置散落在逻辑里就没法逐波调 |
| 玩家碰撞 | `mask = 0` | 不被怪堆卡死，伤害用距离判定 |
| 敌人分散 | 物理层互推（`mask=2`） | 省去 O(n²) 邻域计算 |
| 属性更新 | 全量重算而非就地累加 | 避免被动与套装互相污染导致的数值漂移 |
| 特效 | 固定容量对象池 | 高频命中时避免反复 `new` 节点造成掉帧 |
| 音效 | 运行时合成 PCM | 项目没有任何音频素材 |
| 投射物父节点 | `arena` | 挂在玩家下会跟着玩家移动 |
| 暂停 | `get_tree().paused` + `PROCESS_MODE_ALWAYS` | 升级/暂停/结算界面需要在暂停时仍响应输入 |
| 剧情字幕 | 非阻塞浮层，`mouse_filter = IGNORE` | 剧情是氛围层，不该打断战斗节奏 |

---

## 7. 踩坑记录（Godot 4.6 特有，值得记住）

1. **`SpriteFrames.new()` 默认已自带 `default` 动画**，再 `add_animation("default")` 会直接报错。先 `if not sf.has_animation("default")`。
2. **新增 `class_name` 后必须重建全局类缓存**，否则运行（非编辑器）时报 `Could not find type "Player" in the current scope`。执行 `godot --headless --path <项目> --import`。
3. **`Label` 没有 `add_theme_font_size()`**，正确名称是 `add_theme_font_size_override()`。
4. **GDScript 把"从 Variant 推断类型"当作错误**（Warning treated as error）。凡是 `node.get()` / 对未声明方法的调用，都要显式标注类型。
5. **`Node.find_child()` 对运行时动态创建的节点不可靠**。构建时把子节点引用直接存进字典最稳。
6. **`get_node("名字")` 只查直接子节点**，不是递归查找。
7. **本环境的删除/移动会被安全策略拦截**（`safe-delete` 对含中文字符的路径会失败）。清理旧文件前先做好备份。
8. **运行时注册 `InputMap` 必须同时满足两点**：用 `physical_keycode`（中文输入法激活时 `keycode` 会被吞掉）；显式设 `InputEventKey.pressed = true`。
9. **`tree_exited` 回调里不能立刻 `add_child`**，会报 `Parent node is busy setting up children`。用 `call_deferred()`。
10. **`ConfigFile.get_section_keys()` 对不存在的 section 会报错**，读取前先 `has_section()`。
11. **`project.godot` 的渲染设置改动必须重启编辑器 / 重开项目才生效**，只按 F5 不会重新读取。
12. **`apply_dot()` 每帧调用会变成"每帧结算一次伤害"**：它内部把 `_dot_tick` 清零，
    正常应该每 0.25 秒结算一次。持续伤害只在状态切换的那一帧调用一次，靠 `duration` 维持。
13. **PowerShell 捕获 Godot 控制台输出默认按 GBK 解码**，中文日志会全部变成乱码
    （`骞宠　鎬фā鎷` 这种）。跑测试前先执行 `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8`。
14. **`--quit-after N` 的单位是「帧」而不是毫秒**（实测）。headless 下帧率很高：
    冒烟测试约 200 fps（`6000` 帧 ≈ 30 秒），平衡模拟约 3400 fps。
    20 轮平衡模拟约需 **250 万帧**，给成 `2400000` 会在第 8 轮被静默截断——
    日志停在某轮中间且没有报错，极易被误判成"程序崩了"。建议富余给到 `9000000`。
15. **动态方法调用拼错不会在解析期报错**（本项目的真实事故）。
    `main.gd` 的决断保险写成了 `e.aapply_dot(...)`，GDScript 对 `Node` 类型的动态调用
    不做编译期检查，只在运行时打一行 `Invalid call. Nonexistent function 'aapply_dot'`
    然后什么都不发生——**这道"保证波次一定能推进"的兜底从上线起就没生效过**。
    所有现有测试都覆盖不到：冒烟只跑 30 秒（卡在触发阈值前），平衡模拟跑得到但
    ERROR 埋在几千行日志中间。
    ⇒ 教训：**凡是"只在极端情况触发"的保险机制，都必须有一条直接调用它的测试**
    （见 `content_test.gd` 的 `_test_execute_fallback()`，现在会在 0.6 秒内断言血量真的下降）。

16. **波次生成器必须是纯函数**（轮回劫的真实约束）。
    `main.gd` 的 `_spawn_enemy()` **每放一只怪都会重新调用一次 `LevelDB.wave()`**：
    若生成器里用全局 `randi()`，同一波杂兵会各自拿到不同的血量倍率，
    表现为"同样的小妖有的两下一个、有的要七八下"，而且几乎无法定位。
    解法是用波次索引给局部 RNG 播种（`rng.seed = 0x5EED + i * 0x9E37`）并缓存结果。
    `content_test` 里有一条断言：同一索引生成两次必须 `str()` 完全一致。

17. **统计 / 收集类 API 必须挡住 headless 进程**（轮回劫引入的真实污染）。
    图鉴与排行都写 `user://wuwu_save.cfg`，而测试与平衡模拟进程会在几分钟内
    "见到"全游戏内容、也会跑完几十局轮回劫 —— 照常录入的话，玩家下次进游戏
    就会看到 100% 完成的图鉴和一堆不属于自己的纪录。这种失效不崩不报错、事后无从察觉。
    解法：两层闸门 —— `GameState.codex_writable = DisplayServer.get_name() != "headless"`，
    入口 `unlock_codex()` 直接返回 false（连内存都不记），写盘层 `save_game()` 也直接 return。
    **只挡入口会被绕过**：`save_game()` 是全量重写，而 `finish_run → add_coins → save_game()`
    这条链每局都会走一遍。加了写盘层闸门后，跑测试连香蕉币都不会再变。

### 7.1 输入动作一览（`player._ensure_input()`）

| 动作 | 按键 |
| --- | --- |
| `move_left` / `move_right` / `move_up` / `move_down` | `A`/`D`/`W`/`S` + 方向键 |
| `player_dash` | `空格` |
| `player_burst` | `E` |

界面类（`start_screen` / `level_select` / `result_screen` / `pause_menu` / `upgrade_screen`）不走 InputMap，直接读 `_input()` 的 `InputEventKey`。

---

## 8. 已知技术债

- `weapons.gd` 把 8 种武器和 5 种投射物放在同一个文件（约 780 行），建议按武器拆成独立脚本 + 一个 `WeaponDef` 资源。
- `Enemy.TYPES` 同时承担"配置"与"行为分支"，加新敌人类型时要同时改配置与 `_tick_*` 分支。
- 敌人与武器都通过遍历 `Enemy.get_active()` 做范围判定，96 只敌人 × 多武器时是 O(n×m)。若上限提高到 300+ 需要引入空间网格。
- `brother.gd` / `bond_link.gd` 已废弃但仍留在工程里（移动/删除被环境策略拦截），后续可手工清理。
- 程序化音效音色偏电子风，属于占位方案。
- 全部测试都在 headless 下完成，真实 GPU 渲染与实机帧率未验证。
- 轮回劫的精英血量要"由目标血量反推"，依赖 `LevelDB.EnemyDB_BASE_HP`——
  这份常量表与 `enemy.TYPES` 的基础血量**是两处维护**，改敌人基础血量时容易漏掉其中一处。
- `LevelDB._endless_cache` 在同一进程内不会失效。`balance_sim` 的 `--ehp=` 覆盖
  必须在生成任何一波之前设置；若将来支持"运行中改曲线"，需要先清这个缓存。
