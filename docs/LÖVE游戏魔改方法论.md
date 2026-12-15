# LÖVE 游戏魔改方法论（以 Kingdom Rush Origins 为例）

 > 这份文档不是"答案",而是把一步步推导出的结论固化下来。
 > 以后遇到任何 LÖVE 引擎游戏,按这个框架走。

## 核心认知(推导链)

### 1. 区分"数据"和"规则"
- **玩家进度(存档)**:金币、xp、技能点、关卡星数 → 在 `%APPDATA%\<游戏名>\` 的明文 `.lua`
- **程序规则(逻辑)**:塔伤害、子弹、价格、射程 → 在 EXE 内嵌的字节码里
- 改前者叫"改存档",改后者才叫"魔改游戏"

### 2. 看清数据归属
- 塔本身只存 `type/level/price/range/bullet/cooldown`(多久射、射多远)
- **伤害挂在子弹上**:`tt.bullet.damage_min/max`
- 推理方法:从行为反推实现(塔能被封禁→流程层,不是数值层;伤害因怪而异→规则层)

### 3. 继承与改动半径
- `E:register_t("自己", "爸爸")` = 继承,子类没写的字段沿用父类
- 子类**自己覆盖**的字段(如 range=180/200),改父类不影响它
- 想只动一座塔:
  - 直接改它专属子弹(如 `arrow_3` 只被 3 级弓手用)
  - 或新建 `arrow_4 = register_t("arrow_4","arrow_3")`,塔改引用新子弹(最干净)

### 4. 外部覆盖行不通(实验证明)
- 在 EXE 旁建 `kr3\game_templates.lua` 放坏代码 → 游戏照常启动
- 结论:fused LÖVE 模式不读外部同路径文件,必须改 EXE 内嵌那份

### 5. 版本与位数的三重锁
| 项 | 游戏 | 我们曾误用 | 结论 |
|---|---|---|---|
| LuaJIT 版本 | 2.0.4 (字节码 `\x1bLJ\x01`) | 2.1.0 (`\x1bLJ\x02`) | VM 不认高版本,必须 2.0.4 |
| 字节码格式 | 2.0 指令集 | 2.1 指令集不同 | 硬改版本号无效,会崩 |
| 位数 | 32 位 (x86) | 64 位 Python/luajit | 位数不匹配 → WinError 193 |

### 6. 最终工具链(全部已配置)
- **反编译**:`tools\ljd2\luajit-decompiler-v2.exe`(字节码→明文,单向)
- **编译**:游戏自带 `lua51.dll`(2.0.4/32位) + 32位 Python + ctypes 调 `lua_dump`
  - 脚本:`compile_vm32.py`
  - 关键:32 位 Python 只是"搬运工",字节码由 DLL 生成
  - `lua_dump(...,strip=1)`:剥离调试信息,文件更小,有无调试信息不影响游戏运行
- **封装**:Python `zipfile` 读写 EXE(本质是 ZIP)

### 6.5 实战踩坑记录(arrow_3 伤害魔改)

1. **chunkname 对齐**:`luaL_loadfilex(L, path, mode)` 第二个参数是 mode("b"/"t"),**不是 chunkname**!chunkname 由文件名决定。要自定义必须用 `luaL_loadbufferx(L, buf, len, name, mode)`,Python 先把明文读进内存再传。这个 DLL 的 loadbufferx **不会自动加 @**,所以 name 要传 `@./kr3/game_templates.lua`(带 @)才能对齐原版。chunkname 只影响报错/调试,不对齐也能跑,但对齐最稳。
2. **字节码头部**:原版 `1b4c4a01 0019 40 2e...`,`0019`=25 是 chunkname 长度(小端),后面是 `@./kr3/...`。逐字节对比头部可验证对齐。
3. **EXE = stub + ZIP**:开头 108032 字节是完整的 Windows PE 启动器(CPU 真正执行的程序,删了就打不开),后面才是 ZIP 数据。**zipfile 没有原地替换 API**,全量重建法:①读原 EXE 所有条目,写成一个纯 `.zip`(目标条目替换成新字节码);②stub 原样 + 纯 zip 拼成新 EXE。不要试图用 append 模式往带 stub 的文件追加。

### 7. DLL 到底是做什么的(常见困惑)

> "我不是在改 Lua 吗?为什么要碰 DLL?"

- **你改的始终是 Lua 逻辑**。DLL 不是被改的对象,是借来用的**格式转换器 / 翻译机器**。
- 类比:你改一本中文书,但出版社只收盲文。你把盲文翻成普通文字(ljd2 反编译)→ 改字 → 再翻回盲文。DLL 就是那台**盲文打印机**。
- 为什么游戏不直接读明文 Lua?Lua 脚本发布时被编译成**字节码**(二进制中间格式),加载快、体积小、不易被直接篡改。引擎实际执行的是字节码。
- DLL 是什么:`lua51.dll` 就是 **LuaJIT 引擎本身**,游戏靠它执行所有 Lua。它内部自带编译器(`lua_dump`),能把 Lua 源码变成字节码。我们做的事是**借游戏自己的引擎,反过来给我们编译**:
  - `luaL_loadfilex(明文)` → 让 DLL 读你改好的 Lua
  - `lua_dump(...)` → 让 DLL 编译成字节码吐出来
  - Python 只是"搬运工":递明文进去、把吐出的字节码存盘。真正的编译是 DLL 里的 LuaJIT 做的。
- 为什么必须用"游戏的那个"DLL:只有它同时满足版本 2.0.4(`\x1bLJ01`)和 32 位。别人的编译器(2.1/64位)编出的字节码,游戏的 VM 不认。

## 完整操作流程(5步)

1. **提取+反编译**:从 EXE zip 提取 `kr3/game_templates.lua` → ljd2 反编译到 `output\`
2. **改明文**:定位目标块,改数值(如 `damage_min/max` 都设 500 或 450/500)
3. **编译回字节码**:`tools\py32\python.exe compile_vm32.py` → 得到版本01字节码
4. **塞回 EXE**:`zipfile` 以写模式重建 EXE,替换 `kr3/game_templates.lua`;**先备份 EXE**
5. **验证+回滚**:启动游戏看效果;失败用备份恢复

## 实战成果(已验证成功)

目标:3 级弓箭手 `arrow_3` 伤害 5/11 → 450/500。
**结果:进游戏造 3 级弓手打怪,一箭几百伤害、完全生效。整条链路闭环。**

成品文件(都在 `D:\DeepSeek Harness\dsh-work\` 及游戏目录):
- `step2_edit_plain.py` — 锚点精确改明文(只匹配 1 处才改,防误伤)
- `compile_vm32.py` — 32位Python + 游戏DLL 编译字节码(已含 loadbufferx + 带@chunkname)
- `rebuild_exe.py` — 全量重建 EXE(stub + 纯zip)
- `kr3__game_templates.lua.orig` — 修改前的明文备份
- 游戏目录:`Kingdom Rush Origins.exe.BACKUP` / `.OLD` — 原版 EXE 双备份,随时可回滚

验证方法:重编译后先用 ljd2 反编译回读,确认 damage 值正确、行数一致,再塞回 EXE。

## 规则层魔改经验(双英雄示例)

目标:一张地图同时存在两个英雄且分别可控。

### 从行为反推
- 英雄生成:`LU.insert_hero(store, name, pos)`(level_utils.lua:402)
  - **传 name** → 不覆盖 `store.main_hero`,用指定英雄
  - **不传 pos** → 自动用默认出生点(`level.locations.exits[1].pos`)
  - **不传 name** → 用玩家选的英雄,设为 main_hero,并读存档 xp/技能
  - 结尾 `return hero`(485行)
- "一关一个英雄"根源:systems.lua:158 `if not store.main_hero ... then LU.insert_hero(store)`——有主英雄就不再插

### 关键机制:hero-added 信号
- `insert_hero` 结尾 `signal.emit("hero-added", hero)`
- `game_gui.lua` 注册监听 `hero-added` → `hero_added_handler` → 自动 `game_gui:add_hero(hero)`
- **所以第二个英雄 insert 后会自动进 HUD,`self.heroes[2]` 自动存在,hero_2 键自动能选中它**——不需要手动 add_hero
- 时序要求:监听在 `game_gui:init()` 时注册,第二个英雄必须在 init **之后**插入

### 最终最小改动(只改1个文件)
在 `all/game.lua` 的 `game:init()` 里,`game_gui:init(...)` 之后:
```lua
local LU = require("level_utils")   -- 头部补引用(game.lua 原本没有 LU 别名)
...
if not self.store.level.locked_hero and self.store.main_hero then
    LU.insert_hero(self.store, "hero_bravebark")   -- 写死英雄验证
end
```

### 认知点
- 先查"游戏是否已有机制"(hero-added 信号)再动手,能把"改2个文件"简化成"改1个"
- 传 name 的英雄会跳过存档 xp/技能读取,是白板(验证阶段够用)
- 第二个英雄 xp 不存回存档(systems.lua 的 store_hero_xp 只处理 main_hero)——避免覆盖冲突
- 基于**当前已魔改的 EXE**继续改,保留之前的伤害修改

### 踩坑:插入时机(第一版失败)
- 第一版把第二英雄插在 `game:init()` 里,条件用了 `store.main_hero`——但 init 时主英雄还没插(它在 `sys.level:on_update` 里插),条件为假,根本没执行
- **教训**:动态插入要跟在"主英雄插入之后",即 systems.lua:158 的 `LU.insert_hero(store)` 后面,且必须加 `not store.second_hero` 防止 on_update 每帧重复插
- 时序链:主英雄 insert(每帧系统) → 发 hero-added → game_gui 已 init(监听活跃) → 自动 add_hero → heroes[2] 存在 → hero_2 键(默认"5")可选中

### 踩坑:模型不显示(第二版验证成功但看不见)
- 现象:HUD 有、5键能操控、集结点光圈有,但**英雄模型完全不显示**,主英雄正常
- 病因:英雄图集是独立 atlas(`go_hero_bravebark.lua`),靠关卡的 `required_textures` 清单加载。清单来自关卡数据 + 英雄房间的预加载(只加载玩家选中的主英雄)。动态插入的第二英雄图集不在任何清单里 → 渲染时找不到图片
- 诊断手法:**让用户把第二英雄选成主英雄**——若显示正常则证明是图集未加载(而非实体/脚本问题)。这是零成本的对照实验
- 修复:改 `level_utils.lua` 关卡加载函数(~101行),在复制完关卡字段后无条件加:
  ```lua
  if not level.required_textures then level.required_textures = {} end
  table.insert(level.required_textures, "go_hero_bravebark")
  ```
  防御性三分支:nil 建表 / 是表直接用 / 异常另处理。一处改动全关卡生效
- **核心原则**:LÖVE 游戏里实体存在 ≠ 模型显示。运行时动态创建的对象,其资源(图集/音效)必须单独确保已加载

## 动态选第二英雄(玩家指定,非写死)

在"双英雄"基础上,让玩家自己指定第二个英雄,不写死:

### 数据流(记事本=store模式)
1. **存档加字段**:`slot.heroes.selected2 = "hero_xxx"`(玩家在关卡外选,存进存档)
2. **抄到记事本**:`sys.level:init` 里抄主英雄的同一处,加 `store.selected2 = slot.heroes.selected2 or GS.default_hero`(兜底)
3. **造英雄**:`systems.lua` on_update 用 `LU.insert_hero(store, store.selected2)`(不再写死)
4. **加载图片**:`level_utils.lua` load_level 里读存档(走缓存,安全)拿 selected2,拼图集名

### 关键时序坑
- 图集加载(LU.load_level,director:423)发生在存档正式读取(director:431)**之前**
- 所以图集处不能用 `store.selected2`(那时还没抄),要**自己直接读存档**——但 `storage_io` 有缓存,游戏早期已 load_slot,读缓存零成本且一致
- 不要传 force_load,否则可能和后面读到不同版本

### 图集名拼接坑
- 存档英雄名自带前缀:`hero_arivan`
- 图集文件名:`go_hero_arivan`
- 拼接要用 `"go_" .. dyn_hero`,不是 `"go_hero_" .. dyn_hero`(后者变 `go_hero_hero_arivan`,找不到图,模型不显示)

### GUI 化(选英雄不用手改文本)
- 在存档编辑器(KR_Save_Editor.py)加"第二英雄"下拉框,选项来自 HERO_I18N(16个英雄中文名)
- 选完写 selected2 字段,保存到存档。改一次选一次,不用碰文本文件
- 验证技巧:故意选一个和旧写死不同的英雄(如 hero_arivan vs hero_bravebark),一眼区分是否动态生效

## 游戏内选副英雄 + 副英雄满级

### 游戏内选副英雄(screen_map.lua)
- 英雄界面(HeroRoomView,kr3)的"选择"按钮构造在 `initialize`(~4894),add_child 在 ~4963
- 复制一个 GGButton 当"副英雄"按钮,on_click 里:取 `self.selected_index` → `screen_map.hero_data[i].name` → 写 `user_data.heroes.selected2` → `storage:save_slot()`
- 防御:若和主英雄相同则忽略
- UI 不用改标签(玩家靠能否选区分),功能优先

### 副英雄满级(systems.lua)
- 问题:`insert_hero(store, name)` 传了 name → 跳过读档逻辑(`if not name`)→ 白板1级,即使存档里是满级
- 修复(路线B,不动通用函数):造完副英雄后单独设字段
  - `local slot = storage:load_slot()` 已在 on_update 作用域内(~145行)
  - `s2status = slot.heroes.status[store.selected2]`
  - 设 `hero.hero.xp = s2status.xp`、`hero.hero.level`(按 xp 阈值算)、`skills[k].level = v`
- 为什么不动 insert_hero:它是通用函数,Durax 分身等也调用,改动半径大

### 发现问题的方法
"存档满级但游戏白板"→ 反查传 name 导致读档分支被跳过。不是存档问题,是代码分支问题。

### 踩坑:关卡内 restart 副英雄消失
- 现象:进关卡后点"重新开始",副英雄不见了
- 根因:`sys.level:init`(systems.lua ~105)restart 时清 `store.main_hero = nil`,但**没清 second_hero**
  - on_update 条件 `not store.second_hero` 因旧引用还在而为假 → 不再重新创建
- 修复:在 `store.main_hero = nil` 旁加 `store.second_hero = nil`
  - restart 会重建 simulation 实体系统,旧实体已销毁,清引用不会残留
  - 重新创建时 on_update 的满级逻辑会重跑 → 副英雄满级自动恢复

### 踩坑:读存档设满级不生效 → 改硬编码
- 现象:存档里副英雄明明满级满技能,但游戏里一直 1 级(连第一次进关卡都是)
- 排查:确认是第一次进关卡就 1 级(非 restart 特有问题)→ 说明 `s2status = slot.heroes.status[store.selected2]` 那段没拿到数据,整个 if 被跳过
- 最终方案:不依赖存档,直接写死 `xp=115300 / level=10 / 所有 skills.level=3`(遍历 `hero.hero.skills` 全设 3)
- 教训:当数据流时序难查时,能用常量确定的值就直接写死,比追一个读不到的状态更稳
- 注意:LuaJIT 把数字常量编成二进制 double,反编译后的字节码里搜不到明文 `115300` 是正常的;要验证逻辑得**反编译回读**,不能搜字节

## 批量改动:按键 A/S + 黄金长弓攻速

### 按键改造(game_gui.lua)
- 主英雄:`key_shortcuts.hero_1 = settings.key_hero_1 or "a"`(原 KEYPRESS_4)
- 副英雄:`key_shortcuts.hero_2 = settings.key_hero_2 or "s"`(原 KEYPRESS_5)
- 去掉空格:654行 `elseif key == KEYPRESS_SPACE or key == ks.hero_1` → `elseif key == ks.hero_1`
- 用字符串字面量 "a"/"s" 不必加常量; 但要注意 settings 里若存了旧键位会覆盖默认值

### 黄金长弓 tower_silver 攻速(game_templates.lua)
- 攻速 = cooldown(冷却),越小越快。全游戏最小 cooldown=0.1
- 普通射击(list[1])的 `cooldown` 和 `cooldowns={近,远}` 都从 0.7/1.5 改成 0.1/0.1
- 判定射击(list[2])不动
- 只改 tower_silver 块内,用 register_t 锚点切出块再替换,避免误伤其他塔

## 塔升级路线(3级后进阶, kr3/data/tower_menus_data.lua)
| 基础塔 | 1→2 | 2→3 | 3级后进阶(二选一) |
|---|---|---|---|
| 法师塔 | 奥术师高台 | 异能师高台 | 狂野魔术师 / 高等精灵法师 |
| 投石塔 | 巨石环阵 | 石柱环阵 | 大德鲁伊巨石阵 / 怪异树木 |
| 弓箭塔 | 看护者之树 | 看守者之树 | 奥术弓手塔 / 黄金长弓塔 |
| 兵营 | 看守者兵营 | 游侠兵营 | 咏剑士殿堂 / 森林守护者 |
- 数据在 `tower_menus_data.lua`,每个塔的阶段3数组就是3级后可选进阶塔
- 中文名在 zh-Hans.lua(自定义二进制: KEY + 长度字节 + UTF-8值)

## 激活游戏自带 DEBUG 系统(开发者控制台起点)

### 发现:游戏内置完整调试系统,只是发布版关了
- main.lua:`if version.build == "RELEASE" then DEBUG = nil else DEBUG = true end`
- version.lua:`version.build = "RELEASE"` ← 改这一个字符串就激活
- game.lua `init_debug` + `debug_keypressed` 里有十几现成调试键

### 激活方法(最小改动)
- 改 version.lua 一行:`version.build = "RELEASE"` → `"DEBUG"`
- 注意:`version.string`("kr3-desktop-4.2.10")独立于 build,存档的 version_string 用 string 不用 build,改 build 不影响存档判断

### DEBUG 白捡的功能(DEBUG_KEYS_ON 默认 true)
a暂停 / s单步 / x给英雄+500xp / g网格 / h路径 / b塔射程 / f9-f10敌人速度 / - =自动出怪间隔 / [ ]敌人页 / ` 敌人页显示

### 后续:往 debug_keypressed 里加自定义键就能扩展成完整控制台

### 开发者控制台(已实现, game:debug_keypressed 里)
插在 shift/ctrl 定义之后、原逻辑之前。数字键1-5(DEBUG里未被占用):
- `1` 加金币999999:`store.player_gold = ... + 999999`
- `2` 清场:`LU.kill_all_enemies(self.store, true)`(游戏现成函数,discard_gold=true)
- `3` 刷下一波:`self.store.force_next_wave = true`(系统读取的标志位,最可靠——不要去找 systems_by_name,没这个字段)
- `4` 锁血:`store.lives = 999999`(原版上限20,直接写值绕过)
- `5` 选中塔攻速拉满:对 `game_gui.selected_entity` 的 attacks/melee/timed_attacks 递归 fastify,把所有 cooldown/cooldowns 设 0.05

踩坑:
- **if/elseif 链必须闭合**:写了 `if key=="1"...elseif...end` 时,内部的 `if e5 then...end` 之后还要有一个 end 闭合整条链,漏了会 load失败 status=3(语法错误)
- 编译失败时 output 里的明文是旧的,回读"验证"会看到假阳性——必须确认 status=0 才算编译成功
- 注释不进字节码,反编译回读搜不到注释是正常的,搜功能代码(999999/kill_all/fastify)才准

## 难度规则改动: 每波敌人数量翻倍

### 思路(改规则而非数值)
用户明确要求:不改血量/速度/金币数值,而是改规则。敌人数量翻倍 = 规则层面变难。

### 最优改动点(systems.lua spawner)
- 波次数据有68个文件(levelXX_waves_*.lua),逐个改工作量巨大
- 更优:改生成逻辑。systems.lua `spawner()` 里第299行 `for j = 1, s.max do` → `s.max * 2`
- 一处改动,全关卡全模式生效
- 不动273行 max_creeps(宝石掉落逻辑),宝石序号可能偏,但不影响难度,改动半径最小

### DEBUG 关闭
- version.lua `version.build = "DEBUG"` → `"RELEASE"`,编译重建即可

## 新玩法: 无限波次(循环最后一组)

### 原逻辑(systems.lua run 协程)
```
local i = 1
while W:has_group(i) do       -- 波次用完就结束
    local group = W:get_group(i)
    ... i = i + 1
end
return true                    -- done=true → 触发胜利
```
`store.wave_group_total = W:groups_count()`(366行)是总组数。

### 改动(只改while)
```
while true do
    if not W:has_group(i) then i = store.wave_group_total end  -- 超出回到最后一组
    local group = W:get_group(i)
    ...
end
```
- 打完所有预设波次后,i 回绕到 wave_group_total(最后一组,最难),反复刷
- 一处改动实现无限波次,不动 W 模块

### 风险
- 若 wave_group_total=0(某些模式)get_group(0)可能nil; campaign模式正常>0
- 胜利判定(219行)依赖 waves_finished,因协程永不return true,永远不会触发胜利

## 新玩法: 海克斯抽牌(阶段1, 进行中)

目标:LOL海克斯式3选1强化。条件:关卡开始/每5波、3选1、本关有效、数值强化。

### 阶段1最小闭环(已实现)
- 第一波结束后触发:systems.lua run协程在 `while next(store.waves_active)` 之后(第一波spawner完成,i==1时)插入:
  - `store.hex_pick_pending = true; store.paused = true`
  - `while store.hex_pick_pending do coroutine.yield() end` (协程挂起等待)
- 选择处理:game.lua `game:keypressed` 开头(独立于DEBUG):
  - 按1 → `store.player_gold = store.player_gold * 1.5`
  - 按2 → `store.lives = store.lives + 5`
  - 清 hex_pick_pending + 解除 paused
- 关键认知:LÖVE的 keypressed 事件独立于游戏update,暂停时仍派发 → 玩家能按键选择

### 阶段2(已完成)
- 文字提示:在 game:draw() 里 draw_game() 之后加 G.print("HEX CHOICE - [1] GOLD x1.5   [2] LIFE +5", 260, 120)(不依赖DEBUG, 黄色字)
- 每5波触发:条件改为 (第1、5、10、15波后)
- 注意:无限波次回绕后 i 继续增长, 每5波会持续抽牌(合理, 无限模式持续变强)

### 阶段3(已完成): 卡片展示 + 随机3选1
- 强化池4个: 1金币×1.5 / 2生命+5 / 3主英雄满级 / 4全场塔攻速×1.3
- 随机: systems.lua 抽牌时洗牌 pool={1,2,3,4}, 取前3存 store.hex_options
- 卡片绘制: game:draw() 里 G.rectangle("fill", cx, cy, 280, 200) 画3张彩色卡 + G.print 标题
  - 卡片颜色按强化ID取色, 位置 cx=180+(i-1)×320, cy=180
- 选择: game:keypressed 按1/2/3 → 取 hex_options[pick] → 执行对应强化 → 清标志解除暂停
- 坑: 改脚本中途失败(锚点不匹配)会留下半改状态, 必须从 .cardsbackup 恢复再重跑

### 阶段4(第一批扩展, 已完成): 强化池扩到7
- 新增3个强化: 5塔射程×1.5(改 e.attacks.range) / 6金币翻倍(设 store.hex_gold_mult=2, systems加钱处读) / 7塔伤害×1.5(遍历场上塔的 a.bullet 模板改 damage)
- 随机池 {1,2,3,4}→{1..7}, 卡片 names/colors 都扩到7项
- 坑:反编译器把 `{[1]="x",[2]="y"}` 字典写成 `{"x","y"}` 数组——索引仍按1起算,等价;扩表要按数组格式写
- 坑:扩展 if 链要在原 `end` 处改成 `elseif...end`, 不能新开一个 if(会多 end 语法错)
- 金币翻倍实现:systems.lua 两处加钱点 `player_gold + e.enemy.gold * (store.hex_gold_mult or 1)`

### 卡片样式(已完成)
- 画游戏图片API:`local ss = I:s("图片名", true)` → `G.draw(I:i(ss.atlas), ss.quad, x, y, 0, sx, sy)`
- I:s 第二参 true = optional, 找不到返回nil不报错; 用它做容错: 有图用图, 无图回退纯色矩形
- sx/sy = 目标卡片尺寸/图片原始尺寸(ss.size), 缩放绘制
- 卡底图片key最终用`heroPortrait_0001`(144×142, 游戏英雄头像金框)——风格最原生
  - 之前用 notifications_tips_slides(720×557教程卡)风格不对且要拉伸变形
- 不透明:去掉彩色叠加, `G.setColor(255,255,255,255)` + 直接 G.draw 图片原色
- 等比缩放: `scale = 280 / ss.size[1]`, 卡片 280×276, 文字放 cy+230
- 找游戏真实 sprite key: grep 反编译输出里 `KImageView:new("...")` / `I:s("...")`, 比猜key靠谱
- I:i(name) 返回 image 对象; I:s(name) 返回图集sprite结构(含 .atlas/.quad/.size)

### 第二批已完成(实现层): 卡池 7→10 团队化改造
规格见 `docs/hex_cards_10_spec.md`(designer 产出, 保留)。以下为实现层已落地事实; 静态/编译/回读/EXE字节级验证(t6)全绿, 人工进游戏验证清单见 QA 报告(注:QA 报告提及的 `t6_manual_verification_checklist.md` 未实际落盘, 清单内容以 QA 任务报告中的五大项为准)。

#### ID8 敌人减速30% —— factor 方案(非改速度本体)
- 注入点:`all__utils.lua:549` 的 `step`, 乘以 factor:
  `step = step * (e.enemy and simulation.store and store.hex_enemy_speed_factor or 1)`
- 关键决策:**不碰 max_speed 本体**。原因:`game_scripts.lua:10927-10942` 的 golem 会因 max_speed 被反复乘导致 factor 滚雪球; 改 step 只在移动计算时生效, 无累积。
- `e.enemy` + `or 1` 守卫确保只影响敌人(塔/英雄等 step 调用不受影响)。

#### ID9 买塔免费 —— 扣钱点 + 价格判定双守卫
- `all__systems.lua:775` 扣钱点包 `hex_free_towers` 守卫:选中该强化时跳过扣钱。
- `spent` 保持原值(不置0):使卖塔返还金额按原价计算, 避免免费塔卖塔返还异常。
- `game_gui.lua:5613 / 5619` 两处价格判定( affordability/显示 )加同守卫, 保证 UI 显示与实扣一致。

#### ID10 击杀回血 —— 加金后挂钩 + 上限守卫
- `all__systems.lua:1121` 死亡加金逻辑之后追加回血。
- `cap = 选卡瞬间 lives`(快照), 加 `lives < cap` 守卫后才 `math.min(lives+1, cap)`:防止 lives 已超过 cap 时 `math.min` 反向拉低生命。
- 全部走 store 标志位, 本关有效, restart 自动回滚。

#### 通用改造(6→10 生效前提)
- 抽牌池 `pool = {1..10}`(systems.lua run 协程)。
- 卡面 `names/colors` 各扩到 10 项(game.lua draw):新增 ID8 紫水晶(130,70,210) / ID9 琥珀金(255,160,30) / ID10 翡翠绿(40,210,140), 饱和宝石色与旧7色区分。
- `init` 重置全部 hex 字段, 并修复 `hex_gold_mult` 的 restart 遗留 bug(旧值跨局残留导致金币倍率不回滚)。
- DEBUG 已关(`version.build="RELEASE"`), 所有实现不依赖 DEBUG 块。

#### 协作经验(踩坑记录)
- rules_dev 与 ui_dev 同时改 `tools/ljd2/output/all__game.lua`, 发生覆盖冲突(双方各自基于旧版本写入, 后写覆盖先写)。
- 解决:采用**幂等增量替换**(每步只精确追加改动段、重复跑自动跳过)+ 双方确认最终合并态(names/colors 扩表与 opt8/9/10 选择分支共存)。
- 教训:**多 agent 改同一文件必须写清楚改动段的行号/锚点边界, 且改前改后各自核验一遍合并态**, 否则整表覆盖会吞掉对方改动。

## 脚本分类归档(7→10 轮次沉淀)
脚本按职责分三类目录, **只归档、不移动**(移动会破坏各 agent 验证脚本里的相对路径与各轮重放引用):

### scripts/mods/ —— 一次性魔改步骤脚本(历史留痕)
- 第一批 7 卡:`step_hex_pick.py` / `step_hex_cards.py` / `step_hex_every5.py` / `step_hex_display.py` / `step_hex_card_style.py` / `step_hex_card_style2.py` / `step_hex_batch1_game.py` / `step_hex_batch1_systems.py`
- 第二批 10 卡(本轮):
  - 规则层:`step_hex_rules_10.py` / `step_hex_rules_10_game.py` / `step_hex_rules_10_support.py`(3 个 step 脚本, 幂等增量替换)
  - UI 层:`step_hex_ui_10.py`(names/colors 扩表, 基于磁盘最新明文增量替换)
  - 配套验证:`verify_hex_rules_10_compile.py` / `verify_hex_rules_10_readback.py` / `verify_hex_rules_10_syntax.py` / `verify_hex_ui_10.py`
- 其他机制:`step_infinite_waves.py` / `step_double_spawns.py` / `step_fix_restart.py` / `step_hardcode_max.py` / `step_second_button.py` / 等
- 文档联动:`update_doc_cards.py` / `update_doc_hex5.py`(改文档用的脚本, 归档留痕)

### scripts/build/ —— 编译与 EXE 重建
- 通用编译:`compile_generic.py`(游戏 lua51.dll + 32位Python) / `compile_vm32.py` / `compile_with_game_dll.py`
- EXE 重建(按轮次):`rebuild_exe.py` 系列 / `rebuild_hex.py` / `rebuild_hex5.py` / `rebuild_hex7.py` / `rebuild_hex10.py`(本轮) / `rebuild_infinite.py` / `rebuild_difficulty.py` / `rebuild_debug.py` 等
- 验证:`verify_roundtrip.py` / `verify_t5.py` / `diag_t5.py`

### scripts/analysis/ —— 只读侦查/分析(不改游戏)
- 反编译/提取:`decomp_main.py` / `decomp_main2.py` / `extract_lua.py` / `extract_more.py` / `extract_storage.py`
- 机制定位:`find_handler.py` / `find_hero_limit.py` / `find_keys.py` / `find_render.py` / `kr_find_*` 系列
- 1→10 轮次侦查脚本由 recon 产出于 t1, 结论沉淀在本文与 spec

## 失败回滚记录(踩坑索引)
按"现象 → 根因 → 回滚/修复"索引, 便于复现时快速定位:

| 现象 | 根因 | 回滚/修复 |
|---|---|---|
| 编译 status=3, LÖVE load 失败 | 扩 if 链时新开了 if, 多一个 end 语法错 | 在原 `end` 处改 `elseif...end`;从 `.cardsbackup` / `.hex10bak` 恢复重跑 |
| 改脚本中途失败留下半改状态 | 锚点不匹配导致只写入部分改动 | 从对应 `.bak` 恢复明文再重跑, 不要手工补 |
| 反编译器字典写成数组 `{[1]="x"}`→`{"x"}` | ljd2 输出特性 | 索引仍按 1 起算, 等价;扩表按数组格式写 |
| 金币倍率 restart 后不回滚 | `hex_gold_mult` 遗留值跨局残留 | `init` 里重置全部 hex 字段(本轮已修) |
| golem 减速 factor 滚雪球 | 反复乘 max_speed 本体累积 | 改 step 乘 factor, 不碰 max_speed(本轮 ID8 方案) |
| 击杀回血反而扣血 | lives 已超 cap 时 `math.min(lives+1,cap)` 反向拉低 | 加 `lives < cap` 守卫, cap=选卡瞬间快照(本轮 ID10) |
| 卖塔返还异常 | 免费塔把 spent 置 0 | spent 保持原价, 仅在扣钱点跳过(本轮 ID9) |
| 多 agent 改同一文件互相覆盖 | 双方各基于旧版本整表写入 | 幂等增量替换 + 写清改动段边界 + 改前后核验合并态(本轮 rules_dev/ui_dev 冲突) |
| BACKUP23 ≠ 正式 EXE | t5 覆盖正式 EXE 为 NEWHEX10 后的预期差异 | 属正常, 回滚用 BACKUP23(安装目录 + 工作区副本) |

## 卡池平衡+视觉升级(7→10 之后的第二轮优化)
规格见 `docs/hex_balance_spec.md`(designer 产出, 保留); `docs/hex_cards_10_spec.md` 亦原样保留。本轮只调效果/视觉, 不改抽牌概率。**功能验证(t6)进行中, 结论留空待 QA 报告补录**。

### 平衡评级与调整
高压环境(敌人翻倍+无限波次)下的强度评级:
- 弱:ID1 金币×1.5、ID2 生命+5
- 中:ID3 英雄满级、ID4 塔攻速×1.3、ID5 塔射程+50%
- 强:ID6 金币掉落×2、ID8 敌人减速、ID10 击杀回血
- 超模:ID7 塔伤害×1.5、ID9 买塔免费

调整(全部只改效果):
- ID1:×1.5 → ×2(`game.lua:311`, 卡面 "GOLD x2")
- ID2:+5 → +10(`game.lua:313`, "LIFE +10", campaign 20→30)
- ID3:满级 → 真·7 级 + 技能3(level 10→7, xp 115300→40000, "HERO LV7")
- ID7:×1.5 → ×1.3(damage_min/max 成对改, "TOWER DMG x1.3"), 并做模板回滚修复(见下)
- ID8:减速30% → 20%(`game.lua:372` 的 factor 0.7→0.8, "ENEMY SLOW -20%")
- ID9:买塔免费 → 半价(`hex_tower_discount=0.5`, systems 扣钱点 + game_gui:5613/5619 价格判定 3 处同步, "TOWER HALF-PRICE"; spent 保持原值使卖塔返还正常)
- ID10:击杀回血 cap 收紧到 `max 20`(`game.lua:377` cap=`min(lives,20)`), 防止先堆 ID2 拉高 lives 后回血天花板一起失控
- 保持不动:ID4/ID5/ID6(机制合理, 强度可接受)

### 权重结论
**只调效果, 不改概率**(本轮采用):改动半径小、可验证性强(数值反编译回读一眼可查)、玩家认知一致(卡面数值即实际效果), 且超模卡已靠效果修正解决, 无需压概率兜底。
**加权随机列为 Plan B 备用**(本轮不实施):把 `{1..10}` 等权池改为带权虚拟池(弱卡多填、超模卡少填), 沿用现有 Fisher-Yates 洗牌只改 pool 构造; 若实测仍不平衡再上, 需 QA 统计抽卡分布。

### ID7 模板回滚修复(防链式放大/重开残留)
- 根因:旧 ID7 直接改模板本体 `E:get_template(bn).bullet.damage*=1.5`, 全局持久且 restart 不回滚, 重复选卡会链式放大。
- 修复:选卡时先把每个模板原值存入 `store.hex_dmg_backup[bn]={min,max}`(先 `hex_dmg_backup = hex_dmg_backup or {}`), 再乘 1.3; `systems.lua` init 重置点遍历 `hex_dmg_backup` 把 `damage_min/max` 写回原值, 然后 `store.hex_dmg_backup=nil`。
- 风险:涉及模板全局状态, 必须反编译回读 + 编译 status=0 验证。

### 视觉升级(三层卡片)
- 卡片结构:标题带 + 图标(100×100) + 描述带, 三层布局。
- 10 张卡各有独立 sprite key 图标(游戏内素材), 不再依赖纯色/统一卡底。
- 稀有度分档:**T1=3/7/9**(金红)、**T2=1/4/5/6**(蓝)、**T3=2/8/10**(绿)。
- 字体:标题 Comic Book Italic, 描述 DroidSansMono; 绘制全不透明 `a=255`; 绘制末尾恢复默认字体, 防字体状态污染后续 UI。

### 协作经验(教训固化)
- rules_dev 与 ui_dev 再次同时改 `all__game.lua`, 本轮**严守段落边界**:rules_dev 只动 `keypressed` 按键分支, ui_dev 只动 `draw` 绘制段, 互不越界 → **本轮无覆盖冲突**。
- 教训固化:多 agent 改同一文件, 必须预先写清各自改动段的边界(函数名/行号区间), 只在自己段内做幂等增量替换, 改前改后各自核验合并态。上轮的覆盖冲突正是没划边界导致, 本轮验证了"划边界"有效。

## 紧急修复: 塔升级后 ID5射程/ID7伤害失效
规格见 `docs/hex_upgrade_fix_spec.md`(designer 产出, 保留)。**验证进行中, 结论待 QA 补录**。

### 根因: 升级是深拷贝替换实体, 不是原地改
- 塔升级走 `E:create_entity(upgrade_to)`(`all__systems.lua:766`) 生成全新实体替换旧的, 旧实体字段全部丢弃。
- ID5 旧实现改的是选卡瞬间**场上旧实体**的 `e.attacks.range/short_range` → 升级后新实体回模板初值, 加成丢失。
- ID7 旧实现改的是**子弹模板本体** `E:get_template(bn).bullet.damage_min/max` → 升级后子弹名切换(arrow_1→arrow_2→arrow_3 等), 旧子弹名的模板加成不再命中, 新子弹名模板没被改 → 失效。

### 修法: create_entity 统一挂钩, 一处覆盖新建/升级/restart
- 选卡只 `set` store 标志:`hex_range_mult=1.5` / `hex_dmg_mult=1.3`, 不改实体/模板本体。
- 在 `all__entity_db.lua` 的 `entity_db:create_entity()` 深拷贝返回 `out` 前, 按类型应用:
  - 塔实体(`out.tower` 且 `out.tower.type ~= "build_animation"`, 排除建造/升级占位态):
    `out.attacks.range/short_range *= hex_range_mult`;`out.tower.damage_factor = (or 1) * hex_dmg_mult`。
  - `out` 是深拷贝副本, 改它不污染模板。
- 所有塔(新建/升级/restart 重建)都经此入口 → **一处覆盖三种场景**; 无卡时三重守卫使行为逐字节等价。

### 为何用 tower.damage_factor (引擎原生塔伤害通道)
- `kr3__game_scripts.lua:790` 及十几处子弹脚本原生读 `this.tower.damage_factor`(`:304/461/648/723/906/1170/1241/1531` 等), 参与伤害计算。
- 它是引擎原生塔伤害倍率字段, 子弹脚本创建子弹时自动继承 → **子弹名怎么切(arrow_1/2/3、bolt_elves_2/3)都自动生效**, 比改子弹模板本体干净。
- 与暴击/升级加成是相乘叠加关系, 不冲突; 塔模板无显式该字段 → 用 `or 1` 兜底安全。
- 否决方案 B(改子弹实体 damage):子弹实体无归属信息会误伤敌人/英雄子弹, 且创建后脚本会二次改写 damage 导致效果不纯。

### 删除的旧代码
- `game.lua` opt7 改模板本体段(选卡时的 `hex_dmg_backup` 备份 + `E:get_template(bn).bullet.damage_min/max *= 1.3` 遍历)。
- `systems.lua` init 里遍历 `hex_dmg_backup` 写回模板的回滚块 —— 新方案不改模板, 无需按子弹名备份回滚。

### 防叠乘
- 选卡 `set` 固定倍率值而非 `multiply`; 加 `if not hex_range_mult/hex_dmg_mult` 守卫, 第二次抽到同卡直接跳过。
- 新建/升级塔每次都是全新深拷贝, 从模板默认(damage_factor=1 / 原 range)乘一次 → 天然不叠乘。
- restart 时 store 标志置 nil, 实体随关卡重建读不到标志 → 自动回滚, 无需显式恢复模板。

### 残留风险(未逐塔审计, QA 单独验)
- recon 未逐塔审计是否存在完全不读 `tower.damage_factor` 的伤害路径(如兵营近战 melee/timed_attacks、个别特殊塔)。主流塔攻击脚本均命中, 但**兵营近战士兵、特殊塔是否走 damage_factor 需 QA 单独验证 ID7 是否生效**。

### 协作与备份链
- 新增 `all__entity_db.lua` 为 EXE 重建的**第 5 个替换文件**(原 4 个: systems/game/utils/game_gui); 重建时 5 目标条目需同步替换。
- 备份链:`.BACKUP23`=7卡版前、`.BACKUP24`=平衡版前、`.BACKUP25`=本轮升级修复版前(即平衡版)。回滚到平衡版用 `.BACKUP25`, 到 hex10 用 `.BACKUP24`, 到 7 卡版用 `.BACKUP23`。

### 最终补记: 兵营近战士兵纳入 ID7 伤害倍率(本系列最终改动)
- 问题:qa 从源码标风险 + recon 坐实——兵营士兵走 `melee.attacks[].damage_min/max` 模板常量, **不读 `tower.damage_factor`**, 上面的 create_entity 塔分支对兵营士兵无效, ID7 伤害卡对兵营完全不生效(残留风险被证实)。
- 修复:
  - `entity_db.lua` create_entity 追加 `out.soldier and out.melee.attacks` 分支:遍历 `melee.attacks`, 对 `damage_min/max` 乘 `hex_dmg_mult`, 并打 `_hex_dmg_applied` 标记。
  - `game.lua` opt7 分支追加**在场士兵**遍历补应用(类似在场塔补一次), 覆盖选卡瞬间已存在的士兵。
- `out.soldier` 守卫精确性证据:全库士兵均带 soldier 组件, 敌人/英雄/召唤物不带; 英雄分身走 `clone_entity` 不经 create_entity → 守卫只命中兵营士兵, 不误伤。
- 防叠乘:标记防同表重复应用; 原地复活保留标记不重乘; 升级重建新实例正常乘一次; deepclone 不改模板本体不污染; restart 标志置 nil 自动回滚; `math.ceil` 保证至少 +30%(避免取整吞掉小幅加成)。
- **ID5 射程对兵营不补**:兵营无 `attacks.range`(`rally_range` 是集结半径、非射程), 补了会破坏平衡。
- 最终 EXE:480414529 字节, sha256=`32b8a6c8...ee3047`; 备份链 `.BACKUP23`=7卡版 / `24`=hex10 / `25`=平衡版 / `26`=升级修复版; 正式 EXE = 最终士兵版。
- 标注:**验证进行中, 待用户实机**。

## 抽牌卡片布局改造 + 按键 Q/W/空格(本系列最终布局版)
**验证进行中, 待用户实机**。

### 坐标系侦查(先搞清 draw_game 的坐标状态)
- `draw_game` 内部 `G.push`/`G.pop` 各 15 次, 数量平衡 → 函数返回后坐标系仍是屏幕坐标(没有残留 translate/scale)。
- 卡片绘制在 `draw_game()` 返回之后, 因此卡片用的是**屏幕像素坐标**, 但卡面/文案布局原本按逻辑分辨率写死, 换分辨率就错位。
- 参考分辨率 `REF_W=1024 / REF_H=768`;`game_scale = 屏幕像素 / 逻辑像素`(当前窗口缩放系数)。

### 相对化公式(卡片改相对中心逻辑坐标, 自适应分辨率)
绘制卡片前:
```
G.push()
G.translate(origin.x + ref_w * s / 2, origin.y + ref_h * s / 2)  -- 移到屏幕中心
G.scale(s, s)                                                    -- s = game_scale
```
- 卡片改用相对中心的逻辑坐标:`cx = (i-2)*320 - 140`,`cy = -138`(i=1/2/3)。
- 绘制完毕末尾 `G.pop()` 恢复坐标系, 不污染后续 UI。
- 这样卡片布局固定在参考系中心, 缩放/分辨率变化自动适配。

### 居中 + 遮罩
- 半透明黑遮罩 `(0,0,0,120)` 铺满屏幕(压暗背景突出卡片);卡片绘制在其上层, 保持不透明(`a=255`)。
- 底部提示文字改为相对坐标 `(-132, -175)`(相对中心, 随卡片一起缩放定位)。

### 对齐修正
- 图标位置 `cy+46` → `cy+62`(图标下移对齐卡片中线)。
- 角标 `cx+244 / box 26` → `cx+246 / box 24`(角标右移、框缩小, 视觉贴合卡片边缘)。

### 按键改造
- 英雄1 = `"q"`、英雄2 = `"w"`、开波 = `KEYPRESS_SPACE`。
- 删除 `all-desktop/game_gui.lua` 的 `KEYPRESS_SPACE or` 旧条件(避免空格被双重判定); 按键映射由 rules_dev 改此文件, 产物 `game_gui_keys_qw.lua` 回读确认。
- **强制忽略旧 settings 键位字段**:直接硬编码这三个键, 不读存档里的旧键位配置 → 防止旧存档残留键位覆盖新绑定导致兜底失效。

### 最终 EXE 与备份链
- 最终 EXE:480414704 字节, sha256=`6035a21b...`。
- 备份链新增 `.BACKUP27`=士兵版前; 至此五版:`.BACKUP23`=7卡版 / `24`=hex10 / `25`=平衡版 / `26`=升级修复版 / `27`=士兵版; 正式 EXE = 最终布局版。

## 最终定稿: 按两份文档回退简化版 + 品牌改名
用户要求"文档为准, 回退到简化版, 按文档继续改"。两份文档:`docs/奥术余烬_改造说明书.md` + `docs/奥术余烬_改造计划书.xlsx`。

### 回退决策
- 用 `.BACKUP23` 回退到 7 卡简化基线(7强化卡 / 花钱建塔 / 双英雄 / 翻倍怪 / 无限波次 / 旧按键), 撤销后续 Roguelike 扩展(塔卡、卡池10→14、合成、0金币建塔、卡片大图/balance/升级修复/士兵/布局改造)。
- 再按说明书 §3.3 做品牌收尾:title / identity / string / bundle_id 改为奥术余烬品牌,`version.build=RELEASE`。
- 最终 EXE:480412744 字节, sha256=`2cbf7389...`。备份链新增 `.BACKUP33`=塔卡大图版、`.BACKUP34`=简化版未改名态。

### 最终状态(交付态)
- 金钱建塔原版(花钱建塔, 非 0 金币)
- 7 强化卡抽牌(卡池 {1..7}, 按 1/2/3 选)
- 双英雄(主+副, 副满级)、每波敌人数量翻倍、无限波次
- 黄金长弓塔极限攻速
- 品牌《奥术余烬》:title/identity/string/bundle_id 改名, identity=`arcane_ember`, build=RELEASE

### 与之前 Roguelike 探索的关系
- 卡池10→14、塔卡、6塔位、合成系统、0金币建塔、卡片大图/平衡/升级修复/士兵/布局改造等, 都是**按计划书/说明书推进的探索过程**, 相关 spec/log 全部保留(`hex_*` / `arcane_ember_day1*` / `arcane_ember_day2_spec.md` 等)。
- **最终交付以文档的简化版为准**:回退到 §3 基线 + 品牌改名, 上述扩展不在交付态内。历史文档作为过程记录, 不删。

## 关键原则
- 改动半径:能只动一行就别动规则
- 先备份再动手
- min/max 成对改,避免随机区间失控
- 文件大小差异不用纠结,逻辑对、版本对、能加载就行
- 推理导航,实验定论(外部覆盖就是实验推翻猜想的例子)
