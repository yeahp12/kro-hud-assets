# Kingdom Rush Origins 风格 HUD 素材

程序化生成的 HUD 素材，配色从游戏原生图集 `gui_common-1.png` 实测提取，非凭空猜测。

## 生成方法

1. `scripts/analysis/extract_hud_palette.py` 从 EXE 内嵌图集提取真实 sprite 与主色：
   - `top_left`: `#201010 #202020 #303020 #505030 #c0b070`
   - `base_powers_bg`: `#303020 #404030 #706040`
   - `base_info_bar`: `#70e000 #30b000`
2. `scripts/analysis/gen_hud_assets.py` 用 Pillow/numpy 按上述配色程序化绘制木纹 + 暗金边框 + 粗黑描边 + 角饰。
3. `scripts/analysis/make_hud_sheet.py` 生成带标签的预览拼图。

## 素材清单

| 文件 | 尺寸 | 用途 |
|---|---|---|
| `hud_status_bg.png` | 400×60 | 顶部状态栏底 |
| `hud_panel.png` | 200×120 | 属性面板底 |
| `hud_slot.png` | 100×50 | 横向卡槽 |
| `hud_slot_square.png` | 60×60 | 方形装备槽 |
| `hud_bar_gold.png` | 120×16 | 金色资源条 |

## 说明

这些是独立 PNG，尚未打包进游戏图集。游戏使用图集 + `gui_common.lua` 的 `f_quad` 索引，
若要实际替换 HUD，需要插入图集空位并写索引，然后重编译重建 EXE。
