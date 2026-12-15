"""从当前正式EXE重新反编译干净明文，覆盖output（防残留污染）。
铁律：每步开工前必跑。校验7卡基线GOLD x1.5+无FUSE/塔卡。
"""
import zipfile, os, shutil, subprocess, time, io, sys
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

EXE = r"D:\software\Kingdom Rush Origins\Kingdom Rush Origins.exe"
ROOT = r"D:\DeepSeek Harness\dsh-work"
LJD = os.path.join(ROOT, "tools", "ljd2", "luajit-decompiler-v2.exe")
OUT = os.path.join(ROOT, "tools", "ljd2", "output")

z = zipfile.ZipFile(EXE)
# 需要刷新的EXE内路径 -> output文件名
targets = {
    "all/game.lua": "all__game.lua",
    "all/systems.lua": "all__systems.lua",
    "all-desktop/game_gui.lua": "all-desktop__game_gui.lua",
    "version.lua": "version.lua",
}

work = os.path.join(ROOT, "tools", "ljd2", "fresh_in")
for i, (exe_path, out_name) in enumerate(targets.items()):
    # 每个文件单独一个批次目录，避免混淆
    batch = os.path.join(work, f"b{i}")
    shutil.rmtree(batch, ignore_errors=True)
    os.makedirs(batch, exist_ok=True)
    data = z.read(exe_path)
    open(os.path.join(batch, out_name), "wb").write(data)

    proc = subprocess.Popen([LJD, batch], cwd=os.path.dirname(LJD),
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    generated = os.path.join(OUT, out_name)
    before = os.path.getmtime(generated) if os.path.exists(generated) else 0
    deadline = time.time() + 20
    while time.time() < deadline:
        if os.path.exists(generated) and os.path.getmtime(generated) > before and os.path.getsize(generated) > 500:
            time.sleep(0.4); break
        time.sleep(0.25)
    proc.terminate()
    try: proc.wait(timeout=2)
    except: proc.kill()

    s = open(generated, encoding="utf-8", errors="replace").read()
    print(f"{out_name}: {len(s)}字符")

# 校验基线
g = open(os.path.join(OUT, "all__game.lua"), encoding="utf-8", errors="replace").read()
checks = {
    "7卡GOLD x1.5": "GOLD x1.5" in g,
    "无FUSE": "FUSE: MERGE" not in g,
    "无塔卡": "TOWER: ARCHER" not in g,
    "无hex_slots": "hex_slots" not in open(os.path.join(OUT,"all__systems.lua"),encoding="utf-8",errors="replace").read(),
    "调参系统在": "_init_ui_card_cfg" in g,
}
print("\n=== 基线校验 ===")
for k, v in checks.items():
    print(f"  {k}: {'OK' if v else 'FAIL'}")
print(f"\n总判定: {'PASS 可开工' if all(checks.values()) else 'FAIL 基线不干净'}")
shutil.rmtree(work, ignore_errors=True)
