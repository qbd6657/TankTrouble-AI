# Windows 运行与存档

1. 将本机整合包完整解压到可写目录，保留相对路径。不要只复制两个 EXE。
2. 安装 Node.js，并确保终端能运行 `node --version`。Rust Bot 另需可用的 `python` 命令。若使用自定义解释器，可在 `launcher/python-path.txt` 单独写入本机 Python 可执行文件路径。
3. 从根目录启动。25 Hz 入口为 `坦克动荡-TankTrouble-25Hz.exe`，60 Hz 入口为 `坦克动荡-TankTrouble-60Hz.exe`。新版本替换文件后需退出并重新启动对应游戏。

25 Hz 的本地控制器已经编入 `游戏-Game/TankTroubleAI.swf`。60 Hz 的本地 AI 依赖后台服务，若提示服务未启动，先检查 Node.js 和目录结构。60 Hz 异常日志在 `60Hz/worker-errors.log`。两种启动器分别保存正常窗口的位置、大小和最大化状态，记录位于 `%LOCALAPPDATA%/TankTrouble/window-25Hz.txt` 和 `window-60Hz.txt`。

## 回放

在主菜单选 Replay，最近的对局排在最前。滚轮、拖动列表或滑块均可浏览。点击一局播放，用 List 返回。提前退出而未结算的对局不会产生完整记录。

后台服务把已完成的回放导出为独立的 `.sol` 副本，分别存放在 `回放-Replays/25Hz` 和 `回放-Replays/60Hz`。副本不能直接双击播放。游戏读取的是 Ruffle 原始存档和索引，备份时请连同隐藏的 `回放-Replays/localhost` 及 `60Hz/回放-Replays` 一起保留。

## 两版实机检查

- 进入「一代 vs 初代」，确认两方能移动、转向和开火。观察近距离对准静止目标时能否及时出手。
- 看到激光箱时，观察一代在能安全脱战且有机会先到的情况下是否优先前往。拾取后应切换至激光瞄准，遇到迫切来弹时允许重新选路。
- 进入「模型观战」检查各对手和特殊道具接管提示。结束一局后从对应版本的 Replay 播放。移动窗口、调整尺寸、正常退出后重开，检查位置和大小。
