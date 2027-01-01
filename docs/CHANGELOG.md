## v1.2.0 · 60 Hz 中盘与评分

- 一代新增拐角交错反弹、重复走位检测、换位和已有弹道覆盖检查。
- 综合分 = 战绩分 × 80% + 存活率 × 10% + 直接击败率 × 10%。胜、平、负分别折算为 1、0.5、0。对手自击不计直接击败。
- RISK 根据来弹时间、擦边距离、出口和对手瞄准估计威胁。WIN 在高危时降低弹药和瞄准优势的权重。两者都是局势估计，未经统计校准。

## v1.1.0 · 60 Hz 对战与评分更新

- 一代会根据对手的移动、急停和转向预测射击位置，近战可边移动边抢射。连射时优先封锁已有弹道尚未覆盖的退路。
- 最后一发综合考虑弹位恢复时间、对方还击速度、掩体和夹击机会。加强墙角反弹、自伤和交叉火力检查。
- 60 Hz 增加 Dot 和七模型评分。五张地图共 210 局，每完成一张图更新累计排名。支持保存退出、继续评分和重新评分。
- 改进回放的玩家颜色、多人名称和本局重打入口。
- 本次版本在 488、489、490 三个固定开局各连续重打 5 局，合计 15 胜，其中一次为对手自伤。该结果仅代表这组测试。

下载 Windows 压缩包，解压到新目录，安装 Node.js 后启动 60 Hz 或 25 Hz 程序。Rust Bot 另需 Python 3。请保留旧目录中的回放和评分存档。

## English

Gen1 now anticipates stops and turns, aims while moving and evaluates crossfire, cover and ammunition recovery. The 60 Hz edition adds Dot, resumable seven-model ratings across five maps and clearer replay controls. Extract the full Windows ZIP and install Node.js. Rust Bot also requires Python 3.
