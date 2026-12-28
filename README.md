# 坦克动荡 TankTrouble AI · 双帧率 AI 对战 / Local AI Battles at 25 and 60 Hz

[简体中文](#zh) · [English](#english)

**[v1.1.0 更新说明 / Release notes](docs/CHANGELOG.md)** · 60 Hz Dot · 七模型评分 · 一代决策升级

<a id='zh'></a>

这个项目给《坦克动荡》增加了可与人类交手、彼此对战和复盘的本地 AI。保留 25 Hz 原生游戏时钟，同时提供独立的 60 Hz 版本。两个版本都能观战 **一代 vs 初代**，也能让一代挑战游戏内置的 Laika 或三个移植对手。

**初代和一代是本项目原创的规则控制器。** 它们读取场上局面、预测移动和碰撞，再输出与玩家相同的移动、转向和开火按键。对局不调用大语言模型，不需要 API 密钥。

**[下载 Windows 完整版 · 25 Hz + 60 Hz](https://github.com/qbd6657/TankTrouble-AI/releases/latest/download/TankTrouble-AI-Windows.zip)**　包含游戏、播放器和全部对手。解压后安装 Node.js，使用 Rust Bot 还需 Python 3。

## 从哪里开始

| 手上的文件 | 第一步 |
| --- | --- |
| Windows 本机整合包 | 解压整个目录，安装 Node.js，双击 `坦克动荡-TankTrouble-25Hz.exe` 或 `坦克动荡-TankTrouble-60Hz.exe`。Rust Bot 另需 Python 3 |
| GitHub 源码 | 先按下方命令运行无界面测试。完整游戏需要另备兼容的游戏文件、播放器及外部模型依赖，见 [构建指南](docs/BUILD.md) |
| 想改 AI | 从 [决策与帧率](docs/AI.md) 读起，控制器按帧率和代际放在 [模型目录](模型-Models/README.md) |
| 想接入其他模型 | 阅读 [模型移植与通信](docs/PORTING.md)，确认输入单位、控制权和超时处理 |

### 快速体验

- **对战一代**　准备界面按 `M` 开始。方向键控制车身，`M` 开火。
- **一代 vs 初代**　红方是一代，绿方是初代。适合观察双方什么时候出手、什么时候留弹。
- **一代 vs Laika**　观察一代和游戏内置 AI 的差异。
- **模型观战**　选择 Hybrid、Hybrid Night2 或 Rust Bot。涉及 Hybrid 系列的对局全程只用普通弹。
- **Replay**　按时间浏览已结算对局。两个版本分别保存回放和窗口位置，详情见 [运行与存档](docs/PLAY.md)。

## 两个版本怎么选

| | 25 Hz 原生版 | 60 Hz 版 |
| --- | --- | --- |
| 每次模拟推进 | 40 ms | 约 16.67 ms |
| 本地初代和一代 | ActionScript 2 编译进 SWF，在游戏内运行 | Node.js 工作线程分别计算，游戏端接收按键 |
| 双人决策 | 同一帧先采集双方输入，再交给游戏执行 | 同一局面并行决策，按时返回的按键当帧执行，超时松键 |
| 每步转向 | 10° | 360° / 86，约 4.19° |
| 修改一代后 | 重新生成 25 Hz SWF | 修改决策源码后重新生成 `brain.mjs` |
| 独立回放 | `回放-Replays/25Hz` | `回放-Replays/60Hz` |

25 Hz 保留原生物理节奏，也包含本项目的菜单、控制器和回放扩展。60 Hz 按秒调整速度、持续时间和碰撞子步。转向取整、输入延迟和墙角碰撞都会改变对局，两个版本不保证逐帧相同。

## 从源码跑一次无界面对照

在项目根目录执行。只需要 Python 3 和 Node.js，测试不启动游戏窗口。

```powershell
python 60Hz/src/compile_worker.py
node 60Hz/tests/laser92.mjs
node 60Hz/tests/compare.mjs 60Hz 66 --aim
```

最后一条命令在 10 张地图上交换双方出生点，共 20 局。它只模拟普通弹，使用近似碰撞和当帧输入。实机道具、残弹平局和运行帧率需分别验证。更多用法见 [测试指南](60Hz/tests/README.md)。

## 代码导航

| 路径 | 内容 |
| --- | --- |
| [模型-Models/25Hz](模型-Models/25Hz) · [模型-Models/60Hz](模型-Models/60Hz) | 两代控制器、预判、走位、道具决策 |
| [launcher/flash](launcher/flash) | 25 Hz 菜单、同步输入、回放和构建脚本 |
| [launcher](launcher) | Windows 启动器、窗口记忆、25 Hz 模型服务和回放导出 |
| [60Hz/src](60Hz/src) | 帧率转换、通信桥、工作线程和 60 Hz 启动器 |
| [60Hz/shared](60Hz/shared) | 60 Hz 游戏端及后台共用的地图、状态和道具逻辑 |
| [60Hz/tests](60Hz/tests) | 可复现的场景测试和对战模拟 |

## 对战 AI 与来源

| 对手 | 来源与适配 |
| --- | --- |
| 初代、一代 | 本项目原创的本地规则控制器，分别适配 25 Hz 和 60 Hz |
| Hybrid、Hybrid Night2 | 移植自 [Cichlider / Killfield](https://github.com/Cichlider/killfield)。两套策略权重共用状态编码器，全程使用普通弹 |
| Rust Bot | 移植自 [SadlorMoon / TankTrouble Rust](https://github.com/SadlorMoon/tank-trouble-rust) 的 Python 规则控制器，适配两版的场景输入和动作时序 |
| Laika | [《坦克动荡2》](https://www.4399.com/flash/137953.htm) 内置 AI |

游戏通过 [Ruffle](https://github.com/ruffle-rs/ruffle) 运行。详见 [第三方来源](THIRD_PARTY.md)。

---

## English

Play against a local AI, watch two controllers compete, or replay a finished match. This unofficial Tank Trouble extension supports the original 25 Hz simulation and a separate 60 Hz version.

**Original (初代) and Gen 1 (一代) are two rule-based controllers developed for this project.** They predict movement and collisions from the game state and issue the same movement, steering and firing inputs available to a player. Both run locally without a language model or API key.

**[Download the Windows bundle · 25 Hz + 60 Hz](https://github.com/qbd6657/TankTrouble-AI/releases/latest/download/TankTrouble-AI-Windows.zip)** — Includes the game, player and all opponents. Install Node.js and, for Rust Bot, Python 3.

### Getting started

- **From source** — Run the headless tests below with Python 3 and Node.js. The [build guide](docs/BUILD.md) lists the additional files needed to run the full game.
- **With a complete Windows installation** — Extract the entire folder, install Node.js and launch `坦克动荡-TankTrouble-25Hz.exe` or `坦克动荡-TankTrouble-60Hz.exe`. Rust Bot also requires Python 3.
- **For developers** — Read about [AI decisions and timing](docs/AI.md), browse the [controllers](模型-Models/README.md), or see how to [integrate another model](docs/PORTING.md). The detailed guides are in Chinese.

### Play and spectate

- **Play Gen 1** — Press `M` on the ready screen to start. Use the arrow keys to move and turn, and `M` to fire.
- **Gen 1 vs Original** — Gen 1 plays red and Original plays green. Watch how each controller chooses when to fire and when to save a shot.
- **Gen 1 vs Laika** — Compare Gen 1 with the built-in game AI.
- **Model matches** — Choose Hybrid, Hybrid Night2 or Rust Bot. All Hybrid matches use standard bullets only.
- **Replay** — Browse completed matches by date. Each version keeps its own [replays and window settings](docs/PLAY.md).

### Choosing a version

| Feature | Native 25 Hz | 60 Hz |
| --- | --- | --- |
| Simulation step | 40 ms | About 16.67 ms |
| Local controllers | ActionScript 2 embedded in the SWF | Separate Node.js workers |
| Two-player input | Both sides decide before movement in the same tick | Both see the same snapshot. On-time commands apply in that tick. Late commands expire |
| Turn per step | 10° | 360° / 86, about 4.19° |
| After editing Gen 1 | Rebuild the 25 Hz SWF | Regenerate `brain.mjs` |
| Replays | `回放-Replays/25Hz` | `回放-Replays/60Hz` |

The 60 Hz version rescales movement, durations and collision checks. Steering increments, input delay and corner collisions can still produce different outcomes.

### Run a headless comparison

From the repository root, run the following commands.

```powershell
python 60Hz/src/compile_worker.py
node 60Hz/tests/laser92.mjs
node 60Hz/tests/compare.mjs 60Hz 66 --aim
```

The last command runs 20 matches across 10 maps, swapping spawn positions on each map. It uses standard projectiles, approximate collisions and same-tick commands. It does not measure desktop performance, special weapons or draws caused by shots still in flight. See the [test guide](60Hz/tests/README.md) for the output format.

### Source map

| Directory | Contents |
| --- | --- |
| [25 Hz models](模型-Models/25Hz) · [60 Hz models](模型-Models/60Hz) | Both generations, prediction, movement and item selection |
| [launcher/flash](launcher/flash) | Native menus, synchronized input, replays and build scripts |
| [launcher](launcher) | Windows launcher, window settings, 25 Hz model service and replay export |
| [60Hz/src](60Hz/src) | Timing conversion, communication bridge, workers and launcher |
| [60Hz/shared](60Hz/shared) | Shared map, state and item logic |
| [60Hz/tests](60Hz/tests) | Scenario tests and match simulations |

## AI opponents and credits

| Opponent | Origin and integration |
| --- | --- |
| Original and Gen 1 | Rule-based controllers developed for this project, with separate 25 Hz and 60 Hz implementations |
| Hybrid and Hybrid Night2 | Ported from [Cichlider / Killfield](https://github.com/Cichlider/killfield). The two policies share a state encoder. Hybrid matches use standard bullets only |
| Rust Bot | Adapted from the Python controller in [SadlorMoon / TankTrouble Rust](https://github.com/SadlorMoon/tank-trouble-rust), with observation and timing adjustments for each simulation rate |
| Laika | The built-in AI from [Tank Trouble 2](https://www.4399.com/flash/137953.htm) |

The game runs in [Ruffle](https://github.com/ruffle-rs/ruffle). See [third-party credits](THIRD_PARTY.md).
