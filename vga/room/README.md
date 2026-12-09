# Nexys 4 DDR 第一人称射击原型

本文只介绍裸机 C 射击原型。原版 Wolfenstein 3D 移植虽复用本目录的 PicoRV32、UART 和 VGA 顶层，但使用不同的固件、按键映射和显示配置，见[原版移植说明](ewolf/README.md)。

PicoRV32 运行裸机 C 程序，渲染三张原创砖墙关卡。CPU 通过 MMIO 写入
320×200 RGB332 后台缓冲。VGA 在垂直消隐时切换缓冲，用 2× 缩放输出
640×480。程序、栈和帧缓冲使用片上 BRAM。

| 板载按键 | 操作 |
|---|---|
| 上、下 | 前进、后退 |
| SW0 | 备用前进，拨回停止 |
| 中央 | 开火 |
| 左、右 | 左转、右转 |
| CPU RESET | 回到初始位置 |

上键和 SW0 在启动后各自检测到一次松开或关闭，才会接受前进输入。

有线 USB 键盘直接插到开发板标为 HOST 的 USB-A 口。W/S 和方向上/下
控制前进和后退，A/D 和方向左/右控制转向。Esc 清除键盘按键状态。
空格或中央键开火，每按一次发射一发。用屏幕中央的准星瞄准靶标。
左上角显示剩余靶标，右上角的白色标记表示关卡。清掉三个靶标后出口
由橙色变为绿色，走进出口进入下一关。通关后出现绿色横条，按空格重玩。

构建需要 LLVM（Clang、LLD、llvm-objcopy）、Yosys、openXC7 和 Python 3。
`CLANG`、`LD_LLD`、`LLVM_OBJCOPY` 可指定相应命令的路径。

```sh
OPENXC7_ROOT=/path/to/openxc7 ./build.sh
iverilog -g2012 -s testbench -o build/room_test picorv32.v keyboard.v serial_keys.v room.v testbench.sv
vvp build/room_test
iverilog -g2012 -s keyboard_tb -o build/keyboard_test keyboard.v keyboard_tb.sv
vvp build/keyboard_test
```

用上一级目录的 Python Windows 下载脚本临时加载
`build/nexys4ddr_room.bit`。板载 UART 以 115200、8N1 发送五列十六进制
数，依次为渲染一帧和相邻两次换帧所用的 100 MHz 时钟周期，以及按键位图、PS/2 诊断字和游戏状态。游戏状态中，低三位是剩余靶标位图，第 4 位表示通关，从第 8 位起是关卡号。
按键位图从低位到高位依次为中央、下、左、右、上、SW0、键盘前进、键盘后退、键盘左转、键盘右转、空格。诊断字低 8 位是最近的有效码，随后各 10 位为有效帧数和坏帧数，再往上两位是 PS/2 数据和时钟电平。每 16 帧
输出一条，启动后第一条的换帧间隔从启动算起。

软核来自 PicoRV32，版本记录在 `upstream.txt`，许可证在 Verilog 文件头。
