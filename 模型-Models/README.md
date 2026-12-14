# 模型目录

两代原创控制器分别放在 `25Hz` 和 `60Hz` 下。初代是保留基线，一代是持续改进的版本。编辑前先确定目标帧率。

| 文件 | 主要职责 |
| --- | --- |
| controller.as | 主决策、对手运动估计、射击搜索和输入输出 |
| maneuvers.as · relocation.as | 连续闪避、路线、转向空间和换位 |
| laser.as · arsenal.as | 激光、道具争夺和特殊武器 |
| duel.as · position.as · planning.as | 一代近战、站位、开火复核和回弹路线 |
| model-bridge.as | 外部模型通信和输入接管 |

25 Hz 还包含原生的 `tactics.as`、`arsenal-world.as` 和 `remote.as`。一代在构建时编入游戏。初代优先使用本地冻结的 `controller.avm1`，缺少时由源码生成。60 Hz 共享逻辑在 `60Hz/shared`，两代 `brain.mjs` 由 `compile_worker.py` 生成，游戏端通信控制器由 `build60.py` 生成。

`共享-Shared` 目录用于 Hybrid 系列，两个帧率目录另含对应 Rust Bot。完整运行资源见 [GitHub Releases](https://github.com/qbd6657/TankTrouble-AI/releases)。详见 [移植说明](../docs/PORTING.md)。
