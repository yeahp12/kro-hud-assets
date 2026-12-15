"""通用编译: 用游戏DLL把明文Lua编译成版本01字节码。参数: 明文 输出 chunkname"""
import ctypes, sys, io
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding="utf-8", errors="replace")

DLL = r"D:\software\Kingdom Rush Origins\lua51.dll"
lua = ctypes.CDLL(DLL)
luaL_newstate = lua.luaL_newstate; luaL_newstate.restype = ctypes.c_void_p
lua_close = lua.lua_close; lua_close.argtypes = [ctypes.c_void_p]
luaL_loadbufferx = lua.luaL_loadbufferx
luaL_loadbufferx.restype = ctypes.c_int
luaL_loadbufferx.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_char_p]
WRITER = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p)
lua_dump = lua.lua_dump
lua_dump.restype = ctypes.c_int
lua_dump.argtypes = [ctypes.c_void_p, WRITER, ctypes.c_void_p, ctypes.c_int]

def compile_lua(plain, out, chunkname):
    L = luaL_newstate()
    buf = open(plain, "rb").read()
    st = luaL_loadbufferx(L, buf, len(buf), chunkname.encode(), None)
    if st != 0:
        print("load失败 status=%d" % st); lua_close(L); return False
    chunks = []
    def writer(L, p, sz, ud):
        chunks.append(ctypes.string_at(p, sz)); return 0
    cb = WRITER(writer)
    res = lua_dump(L, cb, None, 1)
    lua_close(L)
    if res != 0:
        print("dump失败 status=%d" % res); return False
    data = b"".join(chunks)
    open(out, "wb").write(data)
    print("编译成功:", out, len(data), "bytes", "头:", data[:4].hex())
    return True

if __name__ == "__main__":
    if len(sys.argv) >= 4:
        plain, out, chunk = sys.argv[1], sys.argv[2], sys.argv[3]
    else:
        plain = r"D:\DeepSeek Harness\dsh-work\tools\ljd2\output\all__game.lua"
        out = r"D:\DeepSeek Harness\dsh-work\game_MOD.lua"
        chunk = "@./all/game.lua"
    compile_lua(plain, out, chunk)
    d = open(out, "rb").read()
    print("chunkname正确:", chunk.encode() in d[:60])
