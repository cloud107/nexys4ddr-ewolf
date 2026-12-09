# Nexys 4 DDR VGA 原型

本文只介绍最初的 VGA 测试图工程。要运行原版 Wolfenstein 3D，请看[游戏构建与实现说明](room/ewolf/README.md)；三关射击原型另见[裸机房间演示](room/README.md)。

目标器件为 `xc7a100tcsg324-1`。板载逻辑先将带白边的彩色测试图写入
320×200、8 位 RGB332 帧缓冲，再放大两倍输出到 VGA。640×480 画面上下各有
40 行黑边。像素节拍由 100 MHz 板载时钟四分频得到，约 59.52 Hz 帧刷新率。
LED0 闪烁可独立确认 FPGA 正在运行。

安装 Yosys 并解压 openXC7 后运行以下命令，生成
`build/nexys4ddr_vga.bit`。

```sh
OPENXC7_ROOT=/absolute/path/to/openxc7 ./build.sh
```

用 Icarus Verilog 仿真并检查整帧的 RGB 和同步信号。

```sh
iverilog -g2012 -s testbench -o /tmp/nexys-vga-test top.v testbench.sv
vvp /tmp/nexys-vga-test
```

将板上的 USB-JTAG 接口连接到运行 openFPGALoader 的电脑。先确认 JTAG
链上的器件，再临时加载位流。

```sh
openFPGALoader -b nexys_a7_100 --detect
openFPGALoader -b nexys_a7_100 build/nexys4ddr_vga.bit
```

引脚取自 Digilent 的 Nexys-4-DDR-Master.xdc。

## Windows 上通过现有 FTDI 驱动下载

板卡连在 Windows 上时，也可以用 Python 和已安装的 FTDI D2XX
驱动。使用时传入开发板的 FTDI A 通道序列号：

```powershell
python load_windows.py --serial FTDI_CHANNEL_A_SERIAL
python load_windows.py --serial FTDI_CHANNEL_A_SERIAL build/nexys4ddr_vga.bit
```

第一条仅读取 JTAG IDCODE；第二条加载到 FPGA 配置 SRAM 并检查 DONE。
断电后，这次临时配置会丢失。
