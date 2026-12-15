"""从当前EXE反编译 all/scripts.lua 和 kr3/game_scripts.lua 干净明文"""
import zipfile, os, shutil, subprocess, time, io, sys
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

EXE = r"D:\software\Kingdom Rush Origins\Kingdom Rush Origins.exe"
ROOT = r"D:\DeepSeek Harness\dsh-work"
LJD = os.path.join(ROOT, "tools", "ljd2", "luajit-decompiler-v2.exe")
OUT = os.path.join(ROOT, "tools", "ljd2", "output")

z = zipfile.ZipFile(EXE)
targets = [
    ("all/scripts.lua", "all__scripts.lua"),
    ("kr3/game_scripts.lua", "kr3__game_scripts.lua"),
]
for idx, (exe_path, out_name) in enumerate(targets):
    batch = os.path.join(ROOT, "tools", "ljd2", f"bp3batch{idx}")
    shutil.rmtree(batch, ignore_errors=True)
    os.makedirs(batch, exist_ok=True)
    open(os.path.join(batch, out_name), "wb").write(z.read(exe_path))

    gen = os.path.join(OUT, out_name)
    before = os.path.getmtime(gen) if os.path.exists(gen) else 0
    p = subprocess.Popen([LJD, batch], cwd=os.path.dirname(LJD),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.time() + 30
    while time.time() < deadline:
        if os.path.exists(gen) and os.path.getmtime(gen) > before and os.path.getsize(gen) > 500:
            time.sleep(0.4); break
        time.sleep(0.25)
    p.terminate()
    try: p.wait(timeout=2)
    except: p.kill()
    s = open(gen, encoding="utf-8", errors="replace").read()
    print(f"{out_name}: {len(s)}字符")
    shutil.rmtree(batch, ignore_errors=True)
print("刷新完成")
