# TankTrouble AI · 第三方来源 / Credits

## 对战 AI 与来源

| 对手 | 来源与适配 |
| --- | --- |
| 初代、一代 | 本项目原创的本地规则控制器，分别适配 25 Hz 和 60 Hz |
| Hybrid、Hybrid Night2 | 移植自 [Cichlider / Killfield](https://github.com/Cichlider/killfield)。两套策略权重共用状态编码器，特殊道具阶段由一代接管 |
| Rust Bot | 移植自 [SadlorMoon / TankTrouble Rust](https://github.com/SadlorMoon/tank-trouble-rust) 的 Python 规则控制器，适配两版的场景输入和动作时序 |
| Laika | [《坦克动荡2》](https://www.4399.com/flash/137953.htm) 内置 AI |

游戏通过 [Ruffle](https://github.com/ruffle-rs/ruffle) 运行。详见 [第三方来源](THIRD_PARTY.md)。

## AI opponents and credits

| Opponent | Origin and integration |
| --- | --- |
| Original and Gen 1 | Rule-based controllers developed for this project, with separate 25 Hz and 60 Hz implementations |
| Hybrid and Hybrid Night2 | Ported from [Cichlider / Killfield](https://github.com/Cichlider/killfield). The two policies share a state encoder. Gen 1 handles special weapons |
| Rust Bot | Adapted from the Python controller in [SadlorMoon / TankTrouble Rust](https://github.com/SadlorMoon/tank-trouble-rust), with observation and timing adjustments for each simulation rate |
| Laika | The built-in AI from [Tank Trouble 2](https://www.4399.com/flash/137953.htm) |

The game runs in [Ruffle](https://github.com/ruffle-rs/ruffle). See [third-party credits](THIRD_PARTY.md).

## 运行与构建 / Runtime and build tools

- [Ruffle](https://github.com/ruffle-rs/ruffle) · Windows 播放器，随附许可文件见 `Ruffle/LICENSE.md`。The Windows bundle includes the player and its license.
- [Killfield](https://github.com/Cichlider/killfield) · 推理代码、编码器与模型权重。See `模型-Models/共享-Shared/Hybrid/LICENSE` for the scope of the upstream source license.
- [JPEXS FFDec](https://github.com/jindrapetrik/jpexs-decompiler) · 用于构建游戏端脚本。Required only when rebuilding the game scripts.

本项目为非官方扩展，原游戏和第三方组件的权利归各自所有者。This unofficial project is independent of the original developers. Third-party materials belong to their respective owners.
