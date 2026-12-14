# 构建与打包

命令从项目根目录执行。本次使用 Windows、Node.js 22、Python 3.13、Java 8 和 FFDec 26.6.0。构建脚本依赖 Python 标准库。请使用受信任的本地脚本和兼容的游戏文件。

## 只跑 AI

```powershell
python 60Hz/src/compile_worker.py
node 60Hz/tests/close040.mjs
node 60Hz/tests/avoid049.mjs
node 60Hz/tests/rounds95.mjs
node 60Hz/tests/lanes.mjs
node 60Hz/tests/laser92.mjs
node 60Hz/tests/far.mjs
node 60Hz/tests/compare.mjs 60Hz 66 --aim
```

这组命令不依赖 SWF、Ruffle、模型权重或 Python 对手。不要直接编辑生成的 `模型-Models/60Hz/*/brain.mjs`，重新生成会覆盖修改。根目录下 `60Hz/初代-Original` 和 `60Hz/一代-Gen1` 内的同名文件是导入入口，需保留。

## 完整游戏需要的本地文件

| 相对路径 | 内容 |
| --- | --- |
| `游戏-Game/TankTroublev40.swf` | 兼容的 25 Hz 基础影片，项目使用已修正 Laika 创建和返回菜单的本地版本 |
| `游戏-Game/Assets/` | Crate.swf、GameTank.swf、Laika.swf 和 Tank.swf |
| `Ruffle/ruffle.exe` | 桌面播放器及其配套许可文件 |
| `模型-Models/共享-Shared/Hybrid/` | policy.mjs、encoder.wasm、hybrid.json 和 hybrid.bin |
| `模型-Models/共享-Shared/Hybrid Night2/` | 第二套 hybrid.json 和 hybrid.bin |
| 两个帧率目录下的 Rust Bot | 见 [移植说明](PORTING.md) |

基础影片要匹配脚本使用的帧号、精灵编号和二进制常量。任意版本的同名 SWF 不一定兼容。外部模型依赖供完整模型服务使用，25 Hz 服务启动时会加载 Hybrid 文件。使用有权使用的依赖，源码包不会自动下载它们。

## 编译游戏端

先将 `FFDEC_JAR` 指向完整解压的 FFDec 目录内的 ffdec.jar，保留其依赖库。两个命令分别使用独立的临时目录。修改前备份已有游戏产物。

```powershell
$java = (Get-Command java.exe).Source
$ffdec = $env:FFDEC_JAR
python launcher/flash/build_movie.py --java "$java" --ffdec "$ffdec" --input 游戏-Game/TankTroublev40.swf --output 游戏-Game/TankTroubleChatGPT.swf --work build/25
python 60Hz/src/build60.py --java "$java" --ffdec "$ffdec" --work build/60
```

25 Hz 构建将一代写入游戏，并优先使用 `模型-Models/25Hz/初代-Original/controller.avm1` 冻结基线。源码版没有该文件时，从初代源码编译。修改初代时要留意本机冻结文件是否仍生效。60 Hz 构建会重新生成决策模块、游戏端通信控制器、`60Hz/Battle60.swf` 和 `60Hz/Assets`。仅改 60 Hz 后台决策时，第一节的生成命令就够了。

## 编译 Windows 启动器

```powershell
$csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc /target:winexe /out:坦克动荡-TankTrouble-25Hz.exe /optimize+ /codepage:65001 /r:System.Windows.Forms.dll /r:System.Drawing.dll launcher\WindowMemory.cs launcher\Launcher.cs
& $csc /target:winexe /out:坦克动荡-TankTrouble-60Hz.exe /optimize+ /codepage:65001 /r:System.Windows.Forms.dll /r:System.Drawing.dll launcher\WindowMemory.cs 60Hz\src\Launcher60.cs
```

完整环境可用 `python 60Hz/tests/protocol.py` 检查服务，`坦克动荡-TankTrouble-60Hz.exe --check` 静默检查资源和服务端口。以上都不能代替实际游戏画面和操作验收。

## 打包

```powershell
python tools/package.py
python tools/package.py --local
```

默认输出 `dist/坦克动荡-TankTrouble-GitHub.zip`。仅收录指定的源码、说明和测试，排除原始存档、可执行文件、外部引擎、权重和本机路径。解压后在顶层 README 所在目录初始化 Git 仓库。第二条命令需要完整本机资源，输出 `dist/坦克动荡-TankTrouble.zip`，供个人备份与迁移。两种包都不含回放或构建工具。
