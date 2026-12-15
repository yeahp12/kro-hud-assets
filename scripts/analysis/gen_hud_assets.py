# -*- coding: utf-8 -*-
"""程序化生成游戏风格 HUD 素材。
配色来自真实图集提取:
  top_left: #201010/#202020/#303020/#505030/#c0b070 (深棕黑+暗金)
  base_powers_bg: #303020/#404030/#706040 (暗橄榄木)
  base_info_bar: 绿色进度条 #70e000/#30b000
生成:
  1. hud_panel.png      - 通用 HUD 面板(九宫格, 深木+金边)
  2. hud_slot.png       - 装备/卡片槽位底(深木凹槽)
  3. hud_status_bg.png  - 状态栏底(宽面板)
  4. hud_bar_gold.png   - 金色资源条
"""
import os, io, sys, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")
OUT = r"D:\DeepSeek Harness\dsh-work\artifacts\hudgen"
os.makedirs(OUT, exist_ok=True)
random.seed(42)

# 实测配色
C_DARK   = (32, 16, 16)     # #201010
C_WOOD   = (48, 48, 32)     # #303020
C_WOOD2  = (64, 64, 48)     # #404030
C_GOLD   = (192, 176, 112)  # #c0b070
C_GOLD2  = (112, 96, 64)    # #706040
C_BLACK  = (0, 0, 0)

def wood_texture(w, h, base, variation=10):
    """生成木纹底: 水平木纹 + 噪点"""
    arr = np.zeros((h, w, 3), dtype=np.float32)
    y = np.arange(h)[:, None]
    x = np.arange(w)[None, :]
    # 水平木纹条带
    bands = np.sin(y * 0.45) * variation * 0.5 + np.sin(y * 0.13) * variation * 0.3
    # 纵向轻微变化
    grain = np.sin(x * 0.08 + y * 0.02) * variation * 0.2
    noise = np.random.normal(0, variation * 0.25, (h, w))
    v = bands + grain + noise
    for c in range(3):
        arr[:, :, c] = np.clip(base[c] + v, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGB").convert("RGBA")

def add_ornate_border(img, border=6, gold=C_GOLD, dark=C_BLACK):
    """加成游戏风格的粗描边+金边+角饰"""
    d = ImageDraw.Draw(img)
    w, h = img.size
    # 外黑描边
    d.rectangle([0, 0, w-1, h-1], outline=dark + (255,), width=border)
    # 金边(内缩)
    d.rectangle([border, border, w-border-1, h-border-1], outline=gold + (255,), width=2)
    # 内暗边
    d.rectangle([border+3, border+3, w-border-4, h-border-4], outline=(20,12,10,255), width=1)
    # 四角小金块(游戏风格角饰)
    cs = 8
    for cx, cy in [(border, border), (w-border-cs, border),
                   (border, h-border-cs), (w-border-cs, h-border-cs)]:
        d.rectangle([cx, cy, cx+cs, cy+cs], fill=gold + (255,))
        d.rectangle([cx+2, cy+2, cx+cs-2, cy+cs-2], fill=dark + (255,))
    return img

def gen_panel(w, h, name, base=C_WOOD):
    """通用 HUD 面板"""
    img = wood_texture(w, h, base, variation=12)
    add_ornate_border(img, border=6)
    # 中央暗化(让文字更清晰)
    d = ImageDraw.Draw(img, "RGBA")
    d.rectangle([10, 10, w-10, h-10], fill=(0, 0, 0, 40))
    img.save(os.path.join(OUT, name))
    print(f"  生成 {name} {w}x{h}")

def gen_slot(w, h, name):
    """装备/卡片槽位: 凹槽感(外亮内暗)"""
    img = wood_texture(w, h, C_WOOD2, variation=8)
    d = ImageDraw.Draw(img, "RGBA")
    # 凹槽: 内区暗化
    d.rectangle([4, 4, w-5, h-5], fill=(10, 8, 6, 180))
    # 外金边
    d.rectangle([0, 0, w-1, h-1], outline=C_GOLD + (255,), width=2)
    d.rectangle([2, 2, w-3, h-3], outline=C_BLACK + (255,), width=1)
    # 左上高光(模拟立体)
    d.line([(3, h-4), (3, 3), (w-4, 3)], fill=(255, 220, 140, 160), width=1)
    # 右下阴影
    d.line([(w-4, 4), (w-4, h-4), (4, h-4)], fill=(0, 0, 0, 180), width=1)
    img.save(os.path.join(OUT, name))
    print(f"  生成 {name} {w}x{h}")

def gen_bar(w, h, name, color=(220, 180, 50)):
    """资源条: 金色渐变 + 暗边"""
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([0, 0, w-1, h-1], fill=(20, 15, 10, 255), outline=C_GOLD + (255,), width=2)
    # 内部渐变条
    for x in range(2, w-2):
        t = x / (w-4)
        c = tuple(int(color[i] * (0.85 + 0.15 * math.sin(t * math.pi))) for i in range(3))
        d.line([(x, 3), (x, h-4)], fill=c + (255,))
    # 高光线
    d.line([(3, 3), (w-4, 3)], fill=(255, 240, 180, 200), width=1)
    img.save(os.path.join(OUT, name))
    print(f"  生成 {name} {w}x{h}")

print("程序化生成 HUD 素材:")
gen_panel(400, 60, "hud_status_bg.png", C_DARK)
gen_panel(200, 120, "hud_panel.png", C_WOOD)
gen_slot(100, 50, "hud_slot.png")
gen_slot(60, 60, "hud_slot_square.png")
gen_bar(120, 16, "hud_bar_gold.png")

print("\n输出目录:", OUT)
