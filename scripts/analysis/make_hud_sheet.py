# -*- coding: utf-8 -*-
"""把生成的 HUD 素材拼成一张带标签的展示图，便于直接查看"""
import os, io, sys
from PIL import Image, ImageDraw, ImageFont
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

SRC = r"D:\DeepSeek Harness\dsh-work\artifacts\hudgen"
OUT = r"D:\DeepSeek Harness\dsh-work\artifacts\hudgen\HUD素材预览.png"
names = [
    ("hud_status_bg.png", "状态栏底 400x60"),
    ("hud_panel.png", "属性面板 200x120"),
    ("hud_slot.png", "卡槽 100x50"),
    ("hud_slot_square.png", "方槽 60x60"),
    ("hud_bar_gold.png", "资源条 120x16"),
]
W, H = 900, 900
canvas = Image.new("RGB", (W, H), (245, 240, 225))
d = ImageDraw.Draw(canvas)
try:
    font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 18)
    titlefont = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 26)
except Exception:
    font = titlefont = ImageFont.load_default()
d.text((30, 20), "程序化生成 HUD 素材预览", fill=(40,30,20), font=titlefont)
y = 80
for name, label in names:
    path = os.path.join(SRC, name)
    if not os.path.exists(path):
        continue
    img = Image.open(path).convert("RGBA")
    # 放大2倍显示细节
    scale = 2
    disp = img.resize((img.width*scale, img.height*scale), Image.NEAREST)
    bg = Image.new("RGBA", disp.size, (215,205,185,255))
    bg.alpha_composite(disp)
    canvas.paste(bg.convert("RGB"), (40, y))
    d.text((40 + disp.width + 30, y + disp.height//2 - 12), label, fill=(40,30,20), font=font)
    y += disp.height + 60
canvas.save(OUT)
print(OUT)
