# -*- coding: utf-8 -*-
"""重建 EXE: HUD重塑A+B（商店2x2+技能文字+资源条）。
基于当前正式 EXE(第7步HUD版 480429602)，保留 108032 字节 stub，
替换 1 条目，备份 .BACKUP55，输出 .NEWHUD3 到工作区。
"""
import io, os, sys, zipfile, shutil, hashlib
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")
SRC = r"D:\software\Kingdom Rush Origins\Kingdom Rush Origins.exe"
WORKDIR = r"D:\DeepSeek Harness\dsh-work"
ART = os.path.join(WORKDIR, "artifacts")
PURE = os.path.join(WORKDIR, "kr_pure_hud3.zip")
FINAL = os.path.join(WORKDIR, "Kingdom Rush Origins.exe.NEWHUD3")
BACKUP = os.path.join(WORKDIR, "Kingdom Rush Origins.exe.BACKUP55")
MODS = {
    "all/game.lua": ("game_hud3.lua", 62138),
    "all-desktop/game_gui.lua": ("game_gui_hud3.lua", 145324),
}
CHUNKNAME = {"all/game.lua": b"@./all/game.lua",
             "all-desktop/game_gui.lua": b"@./all-desktop/game_gui.lua"}
KEYS = {"all/game.lua": [b"tower_hand", b"equip_prices"], "all-desktop/game_gui.lua": [b"top_left", b"HudCountersView"]}
def sha(b): return hashlib.sha256(b).hexdigest()[:24]
def sha_stream(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for c in iter(lambda: f.read(4 * 1024 * 1024), b""): h.update(c)
    return h.hexdigest()[:24]
ok_all = True
for p in (FINAL, BACKUP, PURE):
    if os.path.exists(p): print("ABORT 已存在:", p); sys.exit(2)
dm = {}
for k, (fn, sz) in MODS.items():
    d = open(os.path.join(ART, fn), "rb").read()
    h = d[:4] == b"\x1bLJ\x01"; s = len(d) == sz; cn = CHUNKNAME[k] in d[:100]
    print("产物", k, len(d), d[:4].hex(), "版本01", h, "size", s, "chunk", cn)
    ok_all &= h and s and cn; dm[k] = d
for k, keys in KEYS.items():
    miss = [x.decode(errors="replace") for x in keys if x not in dm[k]]
    print("  哨兵", k, "全在" if not miss else ("缺:" + str(miss)))
    ok_all &= (not miss)
if not ok_all: print("ABORT 产物校验失败"); sys.exit(3)
with open(SRC, "rb") as f: stub = f.read(1024 * 1024).find(b"PK\x03\x04")
print("STUB_LEN=", stub)
if stub != 108032: print("ABORT stub"); sys.exit(4)
src_sha = sha_stream(SRC)
shutil.copy2(SRC, BACKUP)
print("备份一致", sha_stream(BACKUP) == src_sha); ok_all &= (sha_stream(BACKUP) == src_sha)
zsrc = zipfile.ZipFile(SRC, "r"); cnt = {k: 0 for k in MODS}
with zipfile.ZipFile(PURE, "w", zipfile.ZIP_DEFLATED) as zout:
    for info in zsrc.infolist():
        data = zsrc.read(info.filename)
        if info.filename in MODS: data = dm[info.filename]; cnt[info.filename] += 1
        ni = zipfile.ZipInfo(info.filename, date_time=info.date_time)
        ni.compress_type = info.compress_type; ni.external_attr = info.external_attr
        ni.internal_attr = info.internal_attr; ni.create_system = info.create_system
        zout.writestr(ni, data)
zsrc.close(); print("替换计数", cnt)
if any(c != 1 for c in cnt.values()): print("ABORT 替换未全命中"); sys.exit(5)
with open(SRC, "rb") as fs, open(FINAL, "wb") as fo:
    fs.seek(0); fo.write(fs.read(stub))
    with open(PURE, "rb") as fz:
        while True:
            c = fz.read(4 * 1024 * 1024)
            if not c: break
            fo.write(c)
print("新EXE", FINAL, os.path.getsize(FINAL))
with open(FINAL, "rb") as f: fs = f.read(stub)
with open(SRC, "rb") as f: ss = f.read(stub)
print("stub字节一致", fs == ss); ok_all &= (fs == ss)
zs = zipfile.ZipFile(SRC); zf = zipfile.ZipFile(FINAL)
ns, nf = zs.namelist(), zf.namelist()
print("条目集合同", ns == nf, "计数", len(nf)); ok_all &= (ns == nf and len(nf) == 1637)
unexpected = 0
for name in ns:
    ds, df = zs.read(name), zf.read(name)
    if name in MODS:
        bo = df == dm[name]; ho = df[:4] == b"\x1bLJ\x01"; co = CHUNKNAME[name] in df[:100]
        print("目标", name, "size", len(df), "sha24", sha(df), "==产物", bo, "版本01", ho, "chunk", co)
        ok_all &= bo and ho and co
    else:
        if ds != df: unexpected += 1; print("!!!意外改动", name, len(ds), len(df))
print("非目标全部原样", unexpected == 0); ok_all &= (unexpected == 0)
gt = zf.read("kr3/game_templates.lua"); gtok = len(gt) == 666782
print("伤害哨兵666782", gtok); ok_all &= gtok
ver = zf.read("version.lua")
dbg = b"DEBUG" not in ver and b"arcane_ember" in ver
print("DEBUG关+identity", dbg); ok_all &= dbg
zs.close(); zf.close()
still = sha_stream(SRC) == src_sha
print("正式EXE未改动", still); ok_all &= still
print("RESULT=", "PASS" if ok_all else "FAIL")
print("NEWBP8 sha24:", sha_stream(FINAL))
sys.exit(0 if ok_all else 6)
