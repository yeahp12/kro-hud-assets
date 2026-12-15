# -*- coding: utf-8 -*-
"""自主检查工具包：无需人眼，程序化验收魔改成果。
用法：
  python autocheck.py exe        # EXE静态核验(字节码/条目/版本/存档)
  python autocheck.py proc       # 进程存活检查
  python autocheck.py shot       # 截图+像素断言
  python autocheck.py all        # 全部
"""
import os, sys, io, subprocess, hashlib, zipfile, time

sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

ROOT = r"D:\DeepSeek Harness\dsh-work"
GAME_DIR = r"D:\software\Kingdom Rush Origins"
EXE = os.path.join(GAME_DIR, "Kingdom Rush Origins.exe")
SAVE = r"C:\Users\yangz\AppData\Roaming\arcane_ember\save\slot_1.lua"
PY32 = os.path.join(ROOT, "tools", "py32", "python.exe")
LJD = os.path.join(ROOT, "tools", "ljd2", "luajit-decompiler-v2.exe")
OUT = os.path.join(ROOT, "tools", "ljd2", "output")
TESSERACT = r"C:\Program Files\Tesseract-OCR\tesseract.exe"

# 当前最终简化版的期望指纹（每次交付后更新）
EXPECT = {
    "size": 480430507,
    "md5": "3b36a053182d8e7107b972ba28e1c96a",
    "entries": 1637,
    "identity": "arcane_ember",
    "build": "RELEASE",
    "title_has": ["Arcane Ember"],
    "pool_7": True,          # 卡池 {1..7}
    "no_fuse": True,         # 无合成卡残留
    "no_tower_cards": True,  # 无塔卡残留
}


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def check_exe_static():
    print("=== [1] EXE 静态核验 ===")
    ok = True
    if not os.path.exists(EXE):
        print("  [FAIL] EXE 不存在"); return False
    size = os.path.getsize(EXE)
    m = md5(EXE)
    print(f"  size: {size} (期望 {EXPECT['size']}) {'OK' if size==EXPECT['size'] else 'FAIL'}")
    print(f"  md5 : {m} {'OK' if m==EXPECT['md5'] else 'FAIL'}")
    ok &= (size == EXPECT["size"] and m == EXPECT["md5"])

    z = zipfile.ZipFile(EXE)
    names = z.namelist()
    print(f"  entries: {len(names)} (期望 {EXPECT['entries']}) "
          f"{'OK' if len(names)==EXPECT['entries'] else 'FAIL'}")
    ok &= (len(names) == EXPECT["entries"])

    # stub 检查
    with open(EXE, "rb") as f:
        head = f.read(1 << 20)
    stub = head.find(b"PK\x03\x04")
    print(f"  stub: {stub} (期望 108032) {'OK' if stub==108032 else 'FAIL'}")
    ok &= (stub == 108032)

    # version.lua: 直接反编译核验
    import shutil
    work = os.path.join(ROOT, "tools", "ljd2", "autocheck_tmp")
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work, exist_ok=True)
    open(os.path.join(work, "version.lua"), "wb").write(z.read("version.lua"))
    proc = subprocess.Popen([LJD, work], cwd=os.path.dirname(LJD),
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(4)
    proc.terminate()
    try: proc.wait(timeout=2)
    except: proc.kill()
    vpath = os.path.join(OUT, "version.lua")
    if os.path.exists(vpath):
        v = open(vpath, encoding="utf-8", errors="replace").read()
        id_ok = f'version.identity = "{EXPECT["identity"]}"' in v
        build_ok = f'version.build = "{EXPECT["build"]}"' in v
        title_ok = all(t in v for t in EXPECT["title_has"])
        print(f"  identity={EXPECT['identity']}: {'OK' if id_ok else 'FAIL'}")
        print(f"  build={EXPECT['build']}: {'OK' if build_ok else 'FAIL'}")
        print(f"  title含{EXPECT['title_has']}: {'OK' if title_ok else 'FAIL'}")
        ok &= (id_ok and build_ok and title_ok)
    else:
        print("  [FAIL] version.lua 反编译失败"); ok = False

    # game.lua 字符串常量核验(字节码里字符串是明文)
    g = z.read("all/game.lua")
    checks = {
        "旧7卡GOLD": b"GOLD" in g,
        "无FUSE:MERGE": b"FUSE: MERGE" not in g,
        "无塔卡TOWER:ARCHER": b"TOWER: ARCHER" not in g,
        "无hex_fuse_mode": b"hex_fuse_mode" not in g,
    }
    for k, v in checks.items():
        print(f"  {k}: {'OK' if v else 'FAIL'}")
        ok &= v
    shutil.rmtree(work, ignore_errors=True)
    print(f"  => EXE静态 {'PASS' if ok else 'FAIL'}")
    return ok


def check_process():
    print("\n=== [2] 进程存活 ===")
    import psutil
    found = []
    for p in psutil.process_iter(["pid", "name", "exe", "create_time"]):
        try:
            exe = p.info.get("exe") or ""
            if "Kingdom Rush Origins" in exe:
                found.append(p)
        except Exception:
            pass
    if not found:
        print("  [FAIL] 游戏未运行")
        return False
    for p in found:
        print(f"  PID {p.pid} 内存 {p.memory_info().rss>>20}MB "
              f"启动 {time.strftime('%H:%M:%S', time.localtime(p.info['create_time']))}")
    print(f"  => 进程 {'PASS' if found else 'FAIL'}")
    return bool(found)


def check_save():
    print("\n=== [3] 存档核验 ===")
    if not os.path.exists(SAVE):
        print("  [FAIL] 存档不存在"); return False
    s = open(SAVE, encoding="utf-8", errors="replace").read()
    import re
    xps = re.findall(r'\["xp"\]\s*=\s*(\d+)', s)
    full = sum(1 for x in xps if int(x) >= 115300)
    ok = len(xps) >= 16 and full >= 16
    print(f"  英雄数 {len(xps)} 满级数 {full} {'OK' if ok else 'FAIL'}")
    print(f"  => 存档 {'PASS' if ok else 'FAIL'}")
    return ok


def check_visual():
    print("\n=== [4] 截图+像素断言 ===")
    import mss
    import numpy as np
    from PIL import Image
    with mss.MSS() as sct:
        mon = sct.monitors[1]
        img = np.array(sct.grab(mon))[:, :, :3]
    h, w = img.shape[:2]
    print(f"  截图 {w}x{h}")
    # 全黑/全白检测(渲染失败)
    mean = img.mean()
    print(f"  平均亮度 {mean:.1f} (>3 且 <250 为正常) "
          f"{'OK' if 3 < mean < 250 else 'FAIL'}")
    # 保存供后续分析
    p = os.path.join(ROOT, "tools", "autocheck", "latest.png")
    Image.fromarray(img).save(p)
    print(f"  已存 {p}")

    # OCR 文字识别(eng包; 中文需 chi_sim 训练数据)
    if os.path.exists(TESSERACT):
        try:
            import pytesseract
            pytesseract.pytesseract.tesseract_cmd = TESSERACT
            txt = pytesseract.image_to_string(Image.open(p), lang="eng")
            lines = [l.strip() for l in txt.split("\n") if l.strip()]
            print(f"  OCR: 识别到 {len(lines)} 行文字")
            for l in lines[:5]:
                safe = l.encode("ascii", "replace").decode("ascii")[:60]
                print(f"    {safe}")
            with open(os.path.join(ROOT, "tools", "autocheck", "latest_ocr.txt"),
                      "w", encoding="utf-8") as f:
                f.write(txt)
            print("  OCR文本存 latest_ocr.txt")
        except Exception as e:
            print(f"  OCR 跳过: {str(e)[:60]}")
    else:
        print("  OCR: tesseract 未安装, 跳过")
    return 3 < mean < 250


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "all"
    results = {}
    if mode in ("exe", "all"): results["exe"] = check_exe_static()
    if mode in ("proc", "all"): results["proc"] = check_process()
    if mode in ("save", "all"): results["save"] = check_save()
    if mode in ("shot", "all"): results["shot"] = check_visual()
    print("\n=== 汇总 ===")
    for k, v in results.items():
        print(f"  {k}: {'PASS' if v else 'FAIL'}")
    print(f"总判定: {'PASS' if all(results.values()) else 'FAIL'}")
