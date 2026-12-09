# Nexys 4 DDR FPS

在 Digilent Nexys 4 DDR（Artix-7 100T）上用 PicoRV32 和 ewolf3d 运行
原版 Wolfenstein 3D Shareware 1.4 的关卡（E1，9 个常规关和 1 个隐藏关）。
这是原版数据的移植，不运行 DOS EXE；不提供原版数据也可以构建下文的三关自制演示。

**推荐上板版：576×288 硬件加速。** VGA 输出仍为 640×480，保留原版风格配色、
状态栏和头像，不加准心。E1M1 出生点静止和固定转向的短测中位数均为 29.76 FPS。

- [原版数据准备、576×288 构建与烧录](vga/room/ewolf/README.md#recommended-576288-hardware-accelerated-build)
- [Windows 键鼠控制](vga/room/ewolf/README.md#windows-keyboard-and-mouse) · [音效与背景音乐](vga/room/ewolf/README.md#windows-sound-effects)

下文的改关示例针对自制演示，不修改原版 WL1 关卡。

## 1. 克隆和准备工具

有仓库写权限的同学可以直接克隆。没有写权限时，先在 GitHub 上 Fork，
再把下面的 URL 换成自己 Fork 的地址。

```sh
git clone https://github.com/cloud107/nexys4ddr-ewolf.git
cd nexys4ddr-ewolf
git switch -c feature/new-level
```

需要 Git、Python 3、主机 C 编译器、支持 RV32 的 Clang、LLD、
llvm-objcopy、Yosys，以及 openXC7 和 openFPGALoader。下载与电脑架构匹配的
openXC7 包并解压。若 LLVM 工具未加入 PATH，可通过 `CLANG`、
`LD_LLD` 和 `LLVM_OBJCOPY` 指定对应程序的绝对路径。
[openXC7 下载](https://github.com/cavearr/toolchain-openxc7-releases/releases) · [openFPGALoader](https://github.com/trabucayre/openFPGALoader)

Apple Silicon 的 Homebrew LLVM 和 LLD 可这样加入当前终端的 PATH：

```sh
export PATH="$(brew --prefix llvm)/bin:$(brew --prefix lld)/bin:$PATH"
```

## 2. 修改关卡

打开 [generate_assets.py](vga/room/ewolf/generate_assets.py)，在 `levels` 末尾添加一个地图元组。每行等宽，地图最多 64×64，四周用墙围起来。每关放一个玩家起点和一个能走到的出口。当前引擎配置最多支持 10 关，实际还受板上固件内存空间限制。

| 字符 | 用途 |
| --- | --- |
| `#` / `%` / `+` | 砖墙 / 石墙 / 金属墙 |
| `.` | 可走地面 |
| `p` / `g` | 玩家起点 / 哨兵 |
| `a` / `m` | 弹药 / 医疗包 |
| `V` / `H` | 南北两侧有墙的门 / 东西两侧有墙的门 |
| `X` | 绿色出口面板，从东侧或西侧接近并按 E |

下面是一张可以追加到 `levels` 的小关。玩家出生时朝东，向前走到出口面板前即可测试切关。

```python
(
    "########",
    "#p....X#",
    "#..a...#",
    "#......#",
    "########",
),
```

| 要改什么 | 入口 |
| --- | --- |
| 关卡、贴图和敌人外观 | [generate_assets.py](vga/room/ewolf/generate_assets.py) |
| 控制、画面输出、关卡切换 | [platform.c](vga/room/ewolf/platform.c) |
| FPGA 顶层、键盘和串口 | [vga/room](vga/room) |

构建时会从 GitHub 下载固定版本的 ewolf3d。[adapt_engine.py](vga/room/ewolf/adapt_engine.py)
负责引擎适配，`generate_assets.py` 生成演示资源。直接修改 `build/generated/` 会在下次构建时被覆盖。

## 3. 构建、上板和验证

从仓库根目录执行下面的命令。第一条构建命令只编译 RISC‑V 固件，可快速检查地图或 C 代码。第二条生成包含固件的 FPGA 位流，运行前将路径替换为实际的 openXC7 安装位置。

```sh
cd vga/room/ewolf
./build.sh --firmware-only
OPENXC7_ROOT=/absolute/path/to/openxc7 ./build.sh
```

将开发板的 USB-JTAG 口连接到电脑，然后临时加载位流到 FPGA：

```sh
openFPGALoader -b nexys_a7_100 --detect
openFPGALoader -b nexys_a7_100 build/nexys4ddr_ewolf.bit
```

接上 VGA 显示器和板载 HOST 键盘。用 **WASD** 移动和转向，
**空格**开火，**E** 开门或使用出口。改关后至少走一次新关入口和出口，
并检查门、敌人和补给的位置。部分直连 HOST 的键盘仍可能出现松键后继续转向的现象。

只有需要把这版设为开机默认程序时，才写入板载 Flash。该命令会覆盖当前启动位流。
烧录和校验完成后，关机将 JP1 设为 SPI，再上电检查 VGA 是否进入游戏。

```sh
openFPGALoader -b nexys_a7_100 -f --verify build/nexys4ddr_ewolf.bit
```

## 4. 提交给同学检查

在开发分支里提交源码和文档，再推到自己有写权限的仓库。
`build/` 已由 Git 忽略，生成的位流可单独传给同学试玩。

```sh
git add vga/room/ewolf/generate_assets.py
git commit -m "Add a new level"
git push -u origin feature/new-level
```

在 GitHub 上从该分支向本项目的 `main` 发 Pull Request，并写明修改内容和上板结果。
[游戏操作、串口和仿真说明](vga/room/ewolf/README.md)
