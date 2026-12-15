# Kingdom Rush Origins 魔改工作台

一个完整的 LÖVE 游戏逆向 + 魔改工具链，从"读游戏字节码"到"改逻辑"到"重建 EXE"全流程打通。

## 快速开始

| 我想做什么 | 怎么做 |
|---|---|
| 改金币/技能/xp | 双击 `app\启动-存档编辑器.bat` |
| 读游戏代码/反编译 | 双击 `app\启动-反编译工具.bat` |
| 了解原理/忘了怎么做 | 看 `docs\LÖVE游戏魔改方法论.md` |
| 看《奥术余烬》Roguelike 改造进度 | 看 `docs\arcane_ember_day1_log.md`（Day1 日志）+ `docs\奥术余烬_改造计划书.xlsx`（计划书） |

## 目录结构

```
dsh-work/
├── README.md              ← 本文件，总入口
├── docs/
│   ├── LÖVE游戏魔改方法论.md   ← 核心知识（原理+踩坑+工具用法+塔升级表+脚本归档+回滚索引）
│   ├── hex_cards_10_spec.md    ← 卡池 7→10 设计规格（t2 交付）
│   └── t6_manual_verification_checklist.md ← QA 报告提及但尚未落盘，内容见 QA 报告
├── app/                   ← 日常 GUI 工具（双击即用）
│   ├── 启动-存档编辑器.bat
│   ├── 启动-反编译工具.bat
│   ├── KR_Save_Editor.py
│   └── KR_Reverse_Tool.py
├── tools/                 ← 底层工具链（勿删）
│   ├── ljd2/              ← 反编译器 + output/(反编译出的明文Lua)
│   ├── py32/              ← 32位Python(加载游戏DLL编译字节码)
│   └── ljbin/ljfull/luajit/ ← LuaJIT编译器尝试(备用)
├── scripts/
│   ├── analysis/          ← 侦查脚本(查询/提取/分析)
│   ├── mods/              ← 每次魔改的一次性脚本(历史记录)
│   └── build/             ← 编译/重建EXE的脚本
├── artifacts/             ← 编译产物(改好的字节码，已塞进EXE)
├── dsh-purge/             ← DSH 插件(已恢复, 需在原位置才能加载)
├── misc/                  ← 下载残留/杂项(含 dsh-purge.zip 原始包)
└── (已清理 tmpclone/ piptest/ 等探索残留)
```

## 当前游戏 EXE 状态

位置：`D:\software\Kingdom Rush Origins\Kingdom Rush Origins.exe`

**当前状态：最终简化版（已按两份文档回退 + 品牌改名）。** 最终 EXE 480412744 字节，sha256=`2cbf7389...`。用户要求"文档为准，回退简化版"，已用 `.BACKUP23` 回退并按说明书做品牌收尾。

**已回退、当前不在交付态**：塔卡（10→14 卡）、合成系统、0 金币建塔、卡片大图/平衡/升级修复/士兵/布局改造等全部 Roguelike 扩展均已撤销（历史 spec/log 保留作过程记录，不删）。

当前保留的魔改（简化版）：
1. 金钱建塔原版（花钱建塔，不取消金币）
2. 7 强化卡抽牌（卡池 {1..7}，按 1/2/3 选，本关有效）
3. 双英雄（主 + 第二英雄，空格/4 选主、5 选副；副英雄满级 + restart 重现）
4. 每波敌人数量翻倍（`s.max*2`）
5. 无限波次（回绕最后一组循环，不触发胜利）
6. 黄金长弓塔极限攻速（普通射击 cooldown 0.1）
7. 品牌《奥术余烬》：title/identity/string/bundle_id 改名，`identity=arcane_ember`，`build=RELEASE`（DEBUG 关）
8. 伤害/其他塔数值保持原版

玩法与完成标准见 `docs\arcane_ember_FINAL.md`；回退决策见方法论文档「最终定稿」章节；改造说明书/计划书见 `docs\奥术余烬_改造说明书.md` 与 `docs\奥术余烬_改造计划书.xlsx`。

备份链：游戏目录 `Kingdom Rush Origins.exe.BACKUP*` / `.OLD*` 逐次备份，可任意步回滚。本轮新增 `.BACKUP33`=塔卡大图版、`.BACKUP34`=简化版未改名态（安装目录 + 工作区副本）。回滚：`.BACKUP34`→简化版未改名态、`.BACKUP33`→塔卡大图版；更早 `.BACKUP23`→7卡版前的原版。`BACKUP33/34 ≠ 当前正式 EXE` 属覆盖预期差异。回滚索引详见 `docs\LÖVE游戏魔改方法论.md`。

## 核心工作流（改任何东西）

1. **反编译**：用反编译工具读出明文 Lua（字节码→源码）
2. **改源码**：在 `tools\ljd2\output\` 里改对应的明文（先备份）
3. **编译**：`pythonw` 跑 `compile_generic.py 输入.lua 输出.lua @chunkname`（必须用 `tools\py32\python.exe`）
4. **重建**：改 `rebuild_*.py` 的替换目标，跑一次（自动备份 EXE + 替换 + 生成新 EXE）
5. **覆盖验证**：新 EXE 覆盖正式 EXE，进游戏看现象

详细原理和踩坑见 `docs\LÖVE游戏魔改方法论.md`。

## 关键认知

- 游戏是 **LÖVE + LuaJIT 2.0.4（32位）**，不是 Unity
- 字节码版本 `\x1bLJ\x01`，编译必须用游戏的 lua51.dll + 32位Python
- EXE = 108032字节PE启动器(stub) + ZIP，重建时必须保留 stub
- 存档是明文 Lua，在 `%APPDATA%\kingdom_rush_origins\`（实际读写 `save\` 子目录）
- 推理导航，实验定论；改动半径越小越好；动手前先备份
