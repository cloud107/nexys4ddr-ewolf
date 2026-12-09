# Nexys 4 DDR 上的 Wolfenstein 3D 原版关卡移植

本项目在 Digilent Nexys 4 DDR（Artix-7 `xc7a100tcsg324-1`）上，用裸机 PicoRV32 运行 ewolf3d 引擎，加载 Wolfenstein 3D Shareware 1.4 的 E1 关卡数据（9 个常规关、1 个隐藏关）。保留地图、墙纹理、敌人和物品精灵、武器以及带主角头像的原版风格状态栏。项目不模拟 DOS、不运行 `WOLF3D.EXE`，也没有复刻 DOS 菜单或原始 256 色渲染器。仓库不包含原版数据；不提供数据时仍可构建原有三关自制演示。

- [快速构建、上板和烧录](#quick-start)
- [引擎、内存和图形实现](#implementation)
- [Windows 键鼠操作与实现](#windows-input)
- [音效与背景音乐](#windows-audio)
- [仿真、性能和当前限制](#verification)

<a name="quick-start"></a>

## 1. 快速构建、上板和烧录

### 工具与原版数据

在 Linux 或 WSL 准备 Git、Python 3、主机 C 编译器、支持 RV32 的 Clang、LLD、`llvm-objcopy`、Yosys、openXC7。仿真另需 Icarus Verilog；烧录可用 openFPGALoader。若 LLVM 工具不在 `PATH`，用 `CLANG`、`LD_LLD`、`LLVM_OBJCOPY` 指定，主机 C 编译器可通过 `CC` 指定。构建第一次需要联网获取固定版本的 [ewolf3d](https://github.com/pbrook/ewolf3d/tree/95ae44a52340b332d03476ad12b3203f17729949)。

| 用途 | 同一版 Shareware 1.4 的本地文件 |
| --- | --- |
| 地图和游戏素材 | `GAMEMAPS.WL1`、`MAPHEAD.WL1`、`VGAHEAD.WL1`、`VSWAP.WL1` |
| 原版状态栏 `--hud` | 另需 `VGADICT.WL1`、`VGAGRAPH.WL1` |
| Windows 音效 | 使用同一个 `VSWAP.WL1` |
| 可选背景音乐 | `AUDIOHED.WL1`、`AUDIOT.WL1` |

请自行准备合法取得的数据。不要提交原版素材、生成的固件或位流、Flash 转储或生成的原版音乐，也不要未经许可转发包含这些素材的产物。

### 推荐配置：576×288 硬件加速版

以下命令在本目录（仓库的 `vga/room/ewolf`）执行。推荐配置为正常游戏，不加 `--practice`。

```bash
export OPENXC7_ROOT=/absolute/path/to/openxc7
./build.sh --wl1 /path/to/unpacked-wl1 \
  --color --hud --host-audio --quality-576-hwwall --mouse-look --strafe
out=build/wl1-color-hud-audio-quality-576-fast-hwwall-mouse-look-strafe/build
bit="$out/nexys4ddr_ewolf_wl1_color_hud_audio_quality_576_fast_hwwall_mouse_look_strafe.bit"
```

`--firmware-only` 可附在命令末尾，只生成固件和仿真所需初始化文件，不生成 FPGA 位流。`--practice` 可单独构建无敌、无限弹药的测试版，勿用作正常开机版本。无素材时直接执行 `./build.sh` 构建原有三关自制演示，生成 `build/nexys4ddr_ewolf.bit`；其关卡可在 [generate_assets.py](generate_assets.py) 修改。

先检查 `$out/report.json` 中的布线后时序。确认目标为 100 MHz 且通过后，接上 USB-JTAG 和 VGA，用以下命令临时加载：

```bash
openFPGALoader -b nexys_a7_100 --detect
openFPGALoader -b nexys_a7_100 "$bit"
```

Windows 也可用 [load_windows.py](../../load_windows.py) 和 FTDI D2XX 驱动临时加载。在本目录执行，把序列号和路径替换为自己的值：

```powershell
python ../../load_windows.py --serial FTDI_CHANNEL_A_SERIAL PATH_TO_BITSTREAM
```

JTAG 临时下载写入 FPGA 配置 SRAM，断电即失效。**只有要替换开机镜像时才写 SPI Flash**。下例先备份本项目所用板卡的 16 MiB Flash，再写入并回读校验；其他板卡需先确认容量。校验完成前不要断开 USB 或断电。

```bash
backup=$(mktemp build/flash-backup.XXXXXX.bin) &&
  openFPGALoader -b nexys_a7_100 --dump-flash --file-size 16777216 "$backup" &&
  [ "$(wc -c < "$backup")" -eq 16777216 ] &&
  openFPGALoader -b nexys_a7_100 -f --verify "$bit"
```

关机后确认 JP1 设为 SPI，再上电用 VGA 检查冷启动。回读校验成功和断电冷启动是两项不同的验证。若用 WSL 的 USB 直通烧录，结束后先把开发板 USB 归还给 Windows，再打开 COM 控制程序。

<a name="implementation"></a>

## 2. 引擎、内存和图形实现

### 从原版数据到 FPGA

1. [build.sh](build.sh) 取固定版本的上游 ewolf3d，再用 [adapt_engine.py](adapt_engine.py) 适配生成的引擎代码：平台接口、显示尺寸、输入和性能计数等都在构建时注入。不要直接修改 `build/` 下的生成文件。
2. [import_wl1.py](import_wl1.py) 校验并准备本地原版资源，保留地图数据；[build_wl1_color.c](build_wl1_color.c) 从原版调色板选择代表色，转换为硬件可用的量化数据。[build_hud.py](build_hud.py) 准备状态栏图形。[pack_wall_columns.py](pack_wall_columns.py) 对已编码的相同墙纹理列去重，576 版用 12 位索引存储，不进一步降低这些列的画质。
3. Clang 和 LLD 生成 RV32 固件，链接脚本 [firmware.ld](firmware.ld) 检查至少留有 4 KiB 栈空间。构建把固件转成 FPGA 内存初始化数据。[synthesize.sh](../synthesize.sh) 用 Yosys 综合，并用 nextpnr 进行布局和布线；时序通过后才打包 `.bit`。

### CPU 和墙面加速器的分工

- **PicoRV32（100 MHz）** 处理游戏逻辑、地图与碰撞、敌人、射线投射和墙列裁剪。精灵（敌人、物品、武器）和状态栏仍由软件绘制；这不是通用 GPU。
- **墙列加速器**在 [room.v](../room.v)。固件经 [platform.c](platform.c) 向 `0x20000100` 上传 16 个 32 位纹理字；相对偏移 `0x40`、`0x44` 传入纹理初值与步进，`0x48` 提交起始显存字、像素位置和列长度。硬件按定点坐标取样，每个像素先读后改写，只替换对应的 4 位，不影响同字节的相邻像素。墙引擎与 CPU 仲裁后台缓冲端口，固件在画精灵之前读取墙寄存器，等墙列写完。
- **直接绘制到后台缓冲**：CPU 从 `0x10000000` 读写后台缓冲；VGA 只读前台缓冲。与早期版本相比，不再保留第三份 CPU 场景缓冲，也不用每帧复制整幅画面。换帧只在垂直消隐时进行，避免扫描中途切换画面。

### 显存、调色板和状态栏

576 版的每个缓冲银行存放 **20,736 个 32 位场景字 + 3,200 个 32 位状态栏字**。场景像素用 4 位索引（每字 8 像素），VGA 扫描时查 16 色 RGB444 调色板；原版 320×40 状态栏单独用 RGB332、放大两倍。两个银行共用片上 BRAM，并不使用板载 DDR2。主内存为 344 KiB，其中最后 8 KiB 映射到 LUTRAM，以便整个设计装进 BRAM。画面不叠加自制版的准心。

VGA 接口始终输出 **640×480**，并非 576×288 的显示模式：场景用最近邻映射到 640×320，状态栏占 640×80，上下各留 40 行黑边。100 MHz 四分频得到 25 MHz 像素时钟，刷新约 59.52 Hz。场景与状态栏同一银行换帧；[hud.c](hud.c) 按银行缓存上次已画的字段和头像，未变化时跳过重画，不能用一个全局标志代替两份缓存。

<a name="windows-input"></a>

## 3. Windows 键鼠操作与实现

通过板子的 USB-JTAG 接口接到 Windows，在设备管理器查看 COM 号。同一个 COM 口只开一个程序；不要把独立键盘桥和音效桥同时开着。用下一节的 `--keyboard` 命令打开控制窗口，保持窗口有焦点。若只用板上标为 HOST 的兼容键盘，则走板上的独立 PS/2 输入路径；下表是 **Windows 控制窗口**的键位。

| 输入 | 动作 |
| --- | --- |
| W / S 或 ↑ / ↓ | 前进 / 后退 |
| A / D | 左移 / 右移，不改变朝向 |
| ← / → | 持续左转 / 右转 |
| 鼠标横移 | 捕获后直接转向，不需要按住鼠标键 |
| 左键 / 空格 | 开火；首次点击只捕获，不开火 |
| E | 使用门、电梯或开关 |
| Esc | 释放鼠标；切出窗口时同时清除 PC 输入并交回 HOST 键盘 |

### Windows 端：采样位移与发送完整状态

[windows_audio.py](windows_audio.py) 用 Tk 的按下和松开事件维护当前按住的键集合，每约 15 ms 汇总一次输入。发送的是**当前按键状态**，不是单独的按下/松开事件，因此可以移动、开火和转向组合使用。鼠标捕获后隐藏光标，用 Win32 `GetCursorPos` 取得坐标，计算光标相对窗口中心的横向位移，再用 `SetCursorPos` 移回中心。垂直移动不影响视角；大位移拆成多个带符号字节在当次发送，不模拟按住左右方向键。键盘转向时优先用键盘并清除待处理鼠标量。捕获后点击发射，主机为快速点击维持约 120 ms 的开火输入，避免短点击落在游戏两次轮询之间。

### UART 协议与输入仲裁

UART 是 **115200 波特、8N1**。FPGA 的 [serial_keys.v](../serial_keys.v) 同步串口输入，在位中心采样并验证停止位，再解析以下字节：

| PC → FPGA | 含义 |
| --- | --- |
| `0x80`～`0xBF` | 低 6 位依次表示前进、后退、左转、右转、开火、使用；更新状态并续约约 100 ms |
| `0xC0`～`0xC3` | 低 2 位分别为 A、D；只有在有效续约期间接收 |
| `0x01`～`0x3F` | 低 6 位按二补码解释，范围 −32～31（非零）；FPGA 累加为带符号 10 位值并在 −512～511 饱和 |
| `0x00` | 清除未消费鼠标位移 |
| `0x40` | 主机主动释放输入，清空状态并恢复 HOST 键盘 |

超时会令 PC 按键、侧移和鼠标输出归零，防止丢线后人物继续走或转。超时清零不等同于 `0x40`：显式释放或复位才切回 HOST。窗口失焦会清除按键集合和鼠标捕获，并尝试发送 `0x40`；关闭时也会尝试释放。

### FPGA 到游戏逻辑

`room.v` 在 PC 和 HOST 键盘之间选择输入。鼠标位移映射到 `0x20000014`，CPU 读时取出并清除；侧移状态映射到 `0x20000018`。固件读取位移后把它加到引擎的 `anglefrac` 固定点角度累加器，保留不足一个角度单位的余量，从而实现比例转向，而不是模拟方向键脉冲。A/D 单独走移动路径，[adapt_engine.py](adapt_engine.py) 复用引擎的 `Thrust`，沿当前视角的 ±90° 做带碰撞的侧移；同时按 A 和 D 不产生侧移。方向键仍然沿原路径转向。

<a name="windows-audio"></a>

## 4. 音效与背景音乐

`--host-audio` 开启音效事件。FPGA 通过 UART 发送形如 `!18` 加换行的十六进制事件编号，**不发送 PCM**。Windows 从本地 `VSWAP.WL1` 提取支持的原始采样，缺少采样的少数事件使用合成提示音。不开背景音乐时可以用 Windows 自带的 `winsound`；启用音乐时用 `pygame` 混音，新的效果可打断上一条效果，但不会打断背景音乐。

在本目录的 Windows Python 环境中运行：

```powershell
python -m pip install pyserial==3.5
python windows_audio.py --port COM3 --keyboard --samples 'C:\path\to\VSWAP.WL1'
```

省略 `--keyboard` 可只监听音效，板载 HOST 键盘可独立使用。加 `--test` 可不占用 COM 口，先测试本机播放。需要音乐时，从本地数据生成 WAV：

```powershell
python -m pip install pyopl==2.0 pygame-ce==2.5.6
python render_bgm.py --data 'C:\path\to\unpacked-wl1' --output build/getthem.wav
python windows_audio.py --port COM3 --keyboard --samples 'C:\path\to\VSWAP.WL1' --bgm build/getthem.wav
```

[render_bgm.py](render_bgm.py) 从原版音频数据解释 OPL 寄存器事件并渲染 E1M1 曲目。当前只循环这首曲目，不随关卡换曲，也无需为开关音乐重刷 FPGA。

<a name="verification"></a>

## 5. 仿真、性能和当前限制

### 推荐配置的整帧仿真

先用第 1 节的完整命令或 `--firmware-only` 生成 576 版固件。当前目录仍为 `vga/room/ewolf`：

```bash
run_dir=build/wl1-color-hud-audio-quality-576-fast-hwwall-mouse-look-strafe
iverilog -g2012 -s testbench \
  -Ptestbench.RAM_BITS=19 -Ptestbench.RAM_BYTES=352256 \
  -Ptestbench.RAM_TAIL_BYTES=8192 -Ptestbench.INDEXED_VIEW=10 \
  -Ptestbench.WALL_HW=1 -Ptestbench.FRAME_TIMEOUT_NS=500000000 \
  -o "$run_dir/test" ../picorv32.v ../keyboard.v ../serial_keys.v ../room.v testbench.sv
(cd "$run_dir" && vvp ./test)
```

| 测试 | 覆盖内容 |
| --- | --- |
| [testbench.sv](testbench.sv) | 固件启动、完整 VGA 场景与 HUD 扫描、两银行及 HUD 缓存复用；可启用帧签名 |
| [wall_column_tb.sv](wall_column_tb.sv) | 墙纹理取样、长度和边界、同字节像素保护、完成等待和换帧隔离 |
| [framebuffer_bus_tb.sv](framebuffer_bus_tb.sv) | 字节掩码、片上内存边界、前后缓冲、实验版精灵 ROM 的寻址与读应答 |
| [serial_keys_tb.sv](../serial_keys_tb.sv) | UART 按键、鼠标位移、侧移、释放和超时路径 |

### 串口测量与性能结果

`ewolf frame` 后八列十六进制数分别是：帧间隔周期、输入、生命、弹药、存活目标数、PS/2 诊断、角度、关卡与通关标志。`ewolf render` 后五列依次是：清屏、墙面、精灵与武器、合成与 HUD、等待换帧的周期数。100 MHz 下，周期数除以 `100000` 得毫秒，`100000000 / 帧间隔周期` 得 FPS。垂直消隐才换帧：跨 2、3、4 次刷新分别约为 29.76、19.84、14.88 FPS。

| 方案 | E1M1 出生点静止中位数 | 固定转向中位数 |
| --- | ---: | ---: |
| 448×224，软件绘制加速，仍复制缓冲 | 19.84 | 14.88 |
| 512×256，软件直接画后台缓冲 | 19.84 | 14.88 |
| 544×272，软件直接画后台缓冲 | 14.88 | 13.39 |
| 544×272，硬件墙列 | 29.76 | 29.76 |
| **576×288，硬件墙列** | **29.76** | **29.76** |

这些是同场景下的短测，不代表所有关卡或最坏帧率。576 版比 544 版多约 12% 的内部场景像素；测试中偶有 19.84 FPS 样本。576 版使用 **132/135 块 RAMB36**，通过完整场景与状态栏仿真，布线后的最高频率估计是 **110.46 MHz**，板上实际仍运行 **100 MHz**；已临时上板测试、写入 SPI 并通过回读校验。512 和 544 的硬件墙面与对应软件版本，前两帧场景和 HUD 的签名一致；这个结果不等同于全战役逐帧验证。已有 E1M1 普通出口进入 E1M2 的试玩验证；未据此宣称整个战役已逐关测试。

`--quality-640-hwwall` 和 `--quality-720-hwwall` 是实验选项：为了腾 BRAM 给更大的双缓冲，将精灵资源移到独立逻辑 ROM，并为 CPU 读响应增加流水。这增加了 LUT 和布线压力。它们都没有完成 100 MHz 时序、全帧仿真和上板实测的完整验证，不建议作为启动镜像，也不能据此认定 FPGA 已达到理论极限。
