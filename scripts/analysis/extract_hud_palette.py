# -*- coding: utf-8 -*-
"""从游戏图集提取 HUD 素材的真实配色/纹理特征，作为程序化生成参数"""
import zipfile, io, os, sys, collections
import numpy as np
from PIL import Image

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

EXE = r"D:\software\Kingdom Rush Origins\Kingdom Rush Origins.exe"
OUT = r"D:\DeepSeek Harness\dsh-work\artifacts\hudgen"
os.makedirs(OUT, exist_ok=True)

z = zipfile.ZipFile(EXE)
# 提取 fullhd 图集(游戏实际用的可能是 ipad, 先都看)
for variant in ["fullhd", "ipad"]:
    p = f"kr3-desktop/assets/images/{variant}/gui_common-1.png"
    try:
        data = z.read(p)
    except KeyError:
        print(p, "不存在"); continue
    img = Image.open(io.BytesIO(data)).convert("RGBA")
    print(f"{variant}: {img.size}")
    img.save(os.path.join(OUT, f"gui_common_1_{variant}.png"))

# 从 lua 索引提取 top_left / base / base_powers_bg 的 f_quad
import re
lua = open(r"D:\DeepSeek Harness\dsh-work\tools\ljd2\output\gui_common.lua",
           encoding="utf-8", errors="replace").read()
targets = ["top_left", "base", "base_powers_bg", "base_info_bar", "base_info_bar_bg"]
img = Image.open(os.path.join(OUT, "gui_common_1_fullhd.png")).convert("RGBA")

print("\n=== 目标 sprite 的图集区域 ===")
for name in targets:
    m = re.search(r"\n\t" + name + r" = \{(.*?)\n\t\}", lua, re.S)
    if not m:
        print(name, "未找到"); continue
    body = m.group(1)
    fq = re.search(r"f_quad = \{\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)\s*\}", body)
    if not fq:
        print(name, "无 f_quad"); continue
    x, y, w, h = map(int, fq.groups())
    crop = img.crop((x, y, x + w, y + h))
    crop.save(os.path.join(OUT, f"sprite_{name}.png"))
    arr = np.array(crop.convert("RGB"))
    # 主色聚类(top8)
    px = arr.reshape(-1, 3)
    # 量化到16级
    q = (px // 16) * 16
    cnt = collections.Counter(map(tuple, q))
    top = cnt.most_common(6)
    total = len(q)
    print(f"{name}: {w}x{h}  主色: " + ", ".join(
        f"#{r:02x}{g:02x}{b:02x}({c*100//total}%)" for (r, g, b), c in top))
print("\n提取完成:", OUT)
