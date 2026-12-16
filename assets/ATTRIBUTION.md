# 美术来源说明

## 主角（2026-10-23 起）：自绘八方向悟空

- **来源**: 本仓生成（`_artgen.py`，工作区根目录，PIL 程序化绘制）
- **许可**: **CC0 1.0 公共领域**（本仓自制，可商用、可修改、无署名义务）
- **本地路径**: `res://assets/player8d/`
  - `idle_<dir>_0/1.png` — 待机呼吸 2 帧 × 8 方向
  - `walk_<dir>_0..3.png` — 步行循环 4 帧 × 8 方向
  - `roll_0.png` — 闪避团身（方向感由代码旋转）
- **说明**: 旧主角 kaili（Monkey Platform Game）已弃用，原文件移至 `assets/_unused/`（不参与导出）。

## 敌人素材：Tiny Creatures（CC0 公共领域，2026-10-22 起）

全部 12 种敌人的像素贴图来自 **Tiny Creatures**（Kenney Tiny 风格扩展包）。

- **页面**: https://opengameart.org/content/tiny-creatures
- **作者**: Clint Bellanger（Kenney 授权制作）
- **许可**: **CC0 1.0 公共领域**（可商用、可修改、无署名义务）
- **本地路径**: `res://assets/enemy_sprites/tiny/<type>.png`（16×16 单帧，共 12 张）

| 敌人类型 | 文件 | 形象 |
| --- | --- | --- |
| grunt 小妖 | `grunt.png` | 绿皮哥布林 |
| brute 蛮兵 | `brute.png` | 甲装兽人 |
| bone 骨兵 | `bone.png` | 骷髅 |
| robot 机关 | `robot.png` | 大嘴兽人 |
| spitter 喷吐 | `spitter.png` | 火焰骷髅 |
| ember 赤妖 | `ember.png` | 红角魔 |
| halberd 金甲卫 | `halberd.png` | 铠甲傀儡（金 tint） |
| captain 天枢校尉 | `captain.png` | 牛魔 |
| golem 石魔 | `golem.png` | 灰石傀儡 |
| warden 巡山将 | `warden.png` | 赤鬼（暖 tint） |
| yeti 雪人王 | `yeti.png` | 雪猿 |
| tianjiang 巡天将 | `tianjiang.png` | 铜傀儡（金 tint） |

- **说明**: scale 按旧命中半径反推（16×scale×0.31 = 旧 max边×旧scale×0.31），平衡零扰动。
  旧 OPP2017 机器人/青蛙/骷髅/雪人猿与自绘石狮已全部弃用，移至 `assets/_unused/`（不参与导出）。

## 武器贴图（2026-10-23 起）：自绘

- **来源**: 本仓生成（`_artgen.py`）
- **许可**: **CC0 1.0 公共领域**
- **本地路径**: `res://assets/weapons/`
  - `staff.png` 金箍棒（金身红箍）／`glow.png` 柔光晕
  - `banana.png` 香蕉回旋镖／`needle.png` 毫毛针／`peach.png` 桃炮弹

## 背景：Monkey Platform Game

- **来源页面**: https://opengameart.org/content/monkey-platform-game
- **作者**: Maria Dajko（声明可自由使用，商业可用；可选署名 `mariadajko@hotmail.com`）
- **当前使用**: 仅 `res://assets/monkey_platform/MonkeyGamePlatform/Background/`（战场背景图）
- **说明**: 该包的角色贴图（Monkey/）已随旧主角一并弃用归档。

## 字体：思源黑体（Noto Sans SC）

- **许可**: SIL Open Font License 1.1（可自由商用/嵌入/子集化）
- **本地路径**: `res://assets/fonts/zh_regular.ttf`（子集化：仅保留工程实际用到的 ~1500 字符）

