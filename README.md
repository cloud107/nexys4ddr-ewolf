# Nexys 4 DDR FPS

运行在 Digilent Nexys 4 DDR（Artix-7 100T）上的第一人称游戏。当前版本使用
ewolf3d 引擎和三张原创关卡，支持 VGA 和键盘。

## 克隆并开始开发

```sh
git clone https://github.com/cloud107/nexys4ddr-ewolf.git
cd nexys4ddr-ewolf
git switch -c feature/new-level
```

关卡定义在 [generate_assets.py](vga/room/ewolf/generate_assets.py)
的 `levels` 中。参考现有地图添加一张同样由等宽行组成的地图。
`p` 是玩家起点，`g` 是哨兵，`a` 和 `m` 是补给，
`V` 和 `H` 是门，`X` 是出口。绿色出口面板需要从左右方向靠近，
面朝面板按 E。保存后重新构建即可把地图编进位流。

## 构建与烧录

在 macOS 或 Linux 上准备 Git、Python 3、主机 C 编译器、支持 RV32 的
Clang、LLD、llvm-objcopy、Yosys 和 openXC7。确保 LLVM 和 Yosys 在 PATH 中，
并把路径替换成你解压 openXC7 的位置。首次构建会下载固定版本的 ewolf3d 源码。

```sh
cd vga/room/ewolf
OPENXC7_ROOT=/path/to/openxc7 ./build.sh
```

连接 USB-JTAG 后，可用 openFPGALoader 临时加载。确认新版后，用第二条命令
写入并校验板载 Flash。关机将 JP1 设为 SPI，再上电即可从 Flash 启动。

```sh
openFPGALoader -b nexys_a7_100 build/nexys4ddr_ewolf.bit
openFPGALoader -b nexys_a7_100 -f --verify build/nexys4ddr_ewolf.bit
```

板载 HOST 键盘已能控制游戏，部分键盘会出现松键后仍转向的问题。
[游戏操作、串口和仿真说明](vga/room/ewolf/README.md)
